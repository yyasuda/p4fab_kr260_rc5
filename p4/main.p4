#include <core.p4>
#include <xsa.p4>

// 08-5k integrated test fixture; requires VNP4 2.5 compilation/qualification.
// P4Fab 106-bit metadata ABI is unchanged.
const bit<16> TEST_ETHER_TYPE = 16w0x88B5;
const bit<48> LOOP_DST  = 48w0x0204F60000A1;
const bit<48> START_DST = 48w0x0204F60000C1;
const bit<48> STOP_DST  = 48w0x0204F60000D1;
const bit<16> INSERT_MAGIC = 16w0xFAB5;
const bit<9> J10A = 9w0x001;
const bit<9> J10C = 9w0x004;
const bit<9> J10D = 9w0x008;
const bit<9> RECIRC = 9w0x080;

struct p4fab_user_metadata_t { bit<64> ingress_timestamp; bit<8> recirc_count; }
struct system_metadata_t { bit<9> egress_port; bit<9> ingress_port; bit<16> packet_length; }
struct metadata_t { p4fab_user_metadata_t user; system_metadata_t system; }
header ethernet_header_t { bit<48> dst_addr; bit<48> src_addr; bit<16> ether_type; }
header metadata_export_header_t {
    bit<16> ingress_port;
    bit<16> egress_port;
    bit<16> recirc_count;
    bit<16> packet_length;
    bit<64> ingress_timestamp;
}
// 8-byte insertion header. Only produced on physical-only final output.
header insertion_header_t {
    bit<16> magic;
    bit<16> header_value;
    bit<16> unaligned_value;
    bit<16> reserved;
}
struct headers_t {
    ethernet_header_t ethernet;
    metadata_export_header_t metadata_export;
    insertion_header_t insertion;
}

parser RecircRegisterCounterParser(packet_in packet, out headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    state start {
        packet.extract(headers.ethernet);
        transition select(headers.ethernet.ether_type) {
            TEST_ETHER_TYPE: parse_metadata;
            default: accept;
        }
    }
    state parse_metadata {
        packet.extract(headers.metadata_export);
        transition accept;
    }
}

control RecircRegisterCounterProcessing(inout headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    // Extern signatures are defined by the VNP4 xsa.p4 architecture.
    Register<bit<16>, bit<2>>(4) header_register;
    Register<bit<16>, bit<2>>(4) loop_register;
    Register<bit<16>, bit<2>>(4) addend_register;
    Register<bit<13>, bit<2>>(4) unaligned_register;
    Counter<bit<64>, bit<2>>(4, CounterType_t.PACKETS) packet_counter;
    Counter<bit<64>, bit<2>>(4, CounterType_t.BYTES) byte_counter;
    Counter<bit<64>, bit<2>>(4, CounterType_t.PACKETS_AND_BYTES) combined_counter;
    action loop_read(in bit<2> i, out bit<16> v) { loop_register.read(i, v); }
    action loop_write(in bit<2> i, in bit<16> v) { loop_register.write(i, v); }
    action header_read(in bit<2> i, out bit<16> v) { header_register.read(i, v); }
    action addend_read(in bit<2> i, out bit<16> v) { addend_register.read(i, v); }
    action unaligned_read(in bit<2> i, out bit<13> v) { unaligned_register.read(i, v); }

    action forward(bit<9> port_mask) { metadata.system.egress_port = port_mask; }
    action drop() { metadata.system.egress_port = 9w0; }
    action default_to_j10b() { metadata.system.egress_port = 9w0x002; }
    table forwarding {
        key = { headers.ethernet.dst_addr : exact; }
        actions = { forward; drop; default_to_j10b; }
        size = 16;
        default_action = default_to_j10b();
    }

    apply {
        bit<16> header_value = 16w0;
        bit<16> loop_value = 16w0;
        bit<16> addend_value = 16w0;
        bit<13> unaligned_value = 13w0;
        bit<2> index = (bit<2>) headers.ethernet.src_addr[1:0];
        bool test_frame = headers.ethernet.ether_type == TEST_ETHER_TYPE;
        bool start_packet = test_frame &&
            metadata.system.ingress_port == J10C && headers.ethernet.dst_addr == START_DST;
        bool stop_packet = test_frame &&
            metadata.system.ingress_port == J10D && headers.ethernet.dst_addr == STOP_DST;
        bool loop_packet = test_frame && headers.ethernet.dst_addr == LOOP_DST;

        metadata.system.egress_port = 9w0;
        if (test_frame) {
            // 08-5n-1提案: loop_registerのReadを、Write可否の条件分岐の
            // 外へ移動し、test_frameの全パケットで無条件に実行する
            // （08-5mで実機検証済みのV7パターン: Readを常時無条件実行、
            // Writeのみ条件付き。単一Register・16-bit幅での排他的
            // Read/Write選択が引き起こすDP Write無効化症状の回避を狙う）。
            // loop_writeの実行条件(start_packet||stop_packet)自体は
            // 変更しない。START/STOPパケットではloop_valueは計算される
            // が後段で参照されず、挙動に影響しない。
            loop_read(2w0, loop_value);

            if (start_packet || stop_packet) {
                bit<16> write_value = 16w0;
                if (start_packet) {
                    write_value = 16w255;
                }
                loop_write(2w0, write_value);
            } else {
                // One read per Register instance on this processing path.
                header_read(2w0, header_value);
                addend_read(2w0, addend_value);
                unaligned_read(index, unaligned_value);

                if (loop_packet) {
                    // Each pass, including the final pass, is counted once.
                    packet_counter.count(index);
                    byte_counter.count(index);
                    combined_counter.count(index);
                    if (loop_value == 16w255) {
                        // Reserved RTL value: recirc_count remains 255 on recirc.
                        metadata.user.recirc_count = 8w255;
                    } else {
                        metadata.user.recirc_count = 8w0;
                    }
                } else if (addend_value != 16w0) {
                    // Separate arithmetic test: 8-bit modulo-256 addition.
                    metadata.user.recirc_count = metadata.user.recirc_count +
                        (bit<8>) addend_value;
                }
            }

            // All test packets, including START/STOP/LOOP, use the same table.
            forwarding.apply();

            // In active loop mode use recirc-only: do not leak a physical
            // copy on every pass. On STOP the table result is used unchanged.
            if (loop_packet && loop_value == 16w255) {
                metadata.system.egress_port = RECIRC;
            }

            // Insert only when no recirc copy is selected. Every eligible
            // distinct packet may receive one header; register is not consumed.
            if (!start_packet && !stop_packet && header_value != 16w0 &&
                metadata.system.egress_port != 9w0 &&
                (metadata.system.egress_port & RECIRC) == 9w0) {
                headers.insertion.setValid();
                headers.insertion.magic = INSERT_MAGIC;
                headers.insertion.header_value = header_value;
                headers.insertion.unaligned_value = (bit<16>) unaligned_value;
                headers.insertion.reserved = 16w0;
            }

            headers.metadata_export.ingress_port = (bit<16>) metadata.system.ingress_port;
            headers.metadata_export.egress_port = (bit<16>) metadata.system.egress_port;
            headers.metadata_export.recirc_count = (bit<16>) metadata.user.recirc_count;
            // packet_length is the length at THIS VNP4 ingress, not after edit.
            headers.metadata_export.packet_length = metadata.system.packet_length;
            headers.metadata_export.ingress_timestamp = metadata.user.ingress_timestamp;
        }
    }
}

control RecircRegisterCounterDeparser(packet_out packet, in headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    apply {
        packet.emit(headers.ethernet);
        packet.emit(headers.metadata_export);
        packet.emit(headers.insertion);
    }
}

XilinxPipeline(RecircRegisterCounterParser(),
               RecircRegisterCounterProcessing(),
               RecircRegisterCounterDeparser()) main;
