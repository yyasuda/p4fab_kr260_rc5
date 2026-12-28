#include <core.p4>
#include <xsa.p4>

struct p4fab_user_metadata_t { bit<64> ingress_timestamp; }
struct system_metadata_t { bit<9> egress_port; bit<9> ingress_port; bit<16> packet_length; }
struct metadata_t { p4fab_user_metadata_t user; system_metadata_t system; }
header ethernet_header_t { bit<48> dst_addr; bit<48> src_addr; bit<16> ether_type; }
header metadata_export_header_t { bit<16> ingress_port; bit<16> packet_length; bit<64> ingress_timestamp; }
struct headers_t { ethernet_header_t ethernet; metadata_export_header_t metadata_export; }

parser CounterFixtureParser(packet_in packet, out headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    state start {
        packet.extract(headers.ethernet);
        packet.extract(headers.metadata_export);
        transition accept;
    }
}

control CounterFixtureProcessing(inout headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    Counter<bit<64>, bit<2>>(4, CounterType_t.PACKETS) packet_counter;
    Counter<bit<64>, bit<2>>(4, CounterType_t.BYTES) byte_counter;
    Counter<bit<64>, bit<2>>(4, CounterType_t.PACKETS_AND_BYTES) combo_counter;
    action set_egress_port(bit<9> port) { metadata.system.egress_port = port; }
    action drop_packet() { metadata.system.egress_port = 9w0; }
    table l2_fwd {
        key = { headers.ethernet.dst_addr : exact; }
        actions = { set_egress_port; drop_packet; }
        size = 16;
        default_action = drop_packet();
    }
    apply {
        bit<2> counter_index = (bit<2>)headers.ethernet.src_addr[1:0];
        headers.metadata_export.ingress_port = (bit<16>)metadata.system.ingress_port;
        headers.metadata_export.packet_length = metadata.system.packet_length;
        headers.metadata_export.ingress_timestamp = metadata.user.ingress_timestamp;
        packet_counter.count(counter_index);
        byte_counter.count(counter_index);
        combo_counter.count(counter_index);
        l2_fwd.apply();
    }
}

control CounterFixtureDeparser(packet_out packet, in headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    apply { packet.emit(headers.ethernet); packet.emit(headers.metadata_export); }
}

XilinxPipeline(CounterFixtureParser(), CounterFixtureProcessing(), CounterFixtureDeparser()) main;
