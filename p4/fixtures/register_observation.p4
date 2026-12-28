#include <core.p4>
#include <xsa.p4>

struct p4fab_user_metadata_t { bit<64> ingress_timestamp; }
struct system_metadata_t { bit<9> egress_port; bit<9> ingress_port; bit<16> packet_length; }
struct metadata_t { p4fab_user_metadata_t user; system_metadata_t system; }

header ethernet_header_t {
    bit<48> dst_addr;
    bit<48> src_addr;
    bit<16> ether_type;
}

// The input adapter supplies the established 12-byte metadata header.  The
// observation fixture consumes it and replaces it with the 32-byte header
// below, leaving the original Ethernet header and unparsed payload intact.
header metadata_export_header_t {
    bit<16> ingress_port;
    bit<16> packet_length;
    bit<64> ingress_timestamp;
}

header register_observation_header_t {
    bit<16> selector;
    bit<16> aligned_value;
    bit<16> unaligned_value;
    bit<16> ingress_port;
    bit<16> packet_length;
    bit<16> reserved_0;
    bit<16> reserved_1;
    bit<16> reserved_2;
    bit<16> reserved_3;
    bit<16> reserved_4;
    bit<16> reserved_5;
    bit<16> reserved_6;
    bit<16> reserved_7;
    bit<16> reserved_8;
    bit<16> reserved_9;
    bit<16> reserved_10;
}

struct headers_t {
    ethernet_header_t ethernet;
    metadata_export_header_t metadata_export;
    register_observation_header_t observation;
}

parser RegisterObservationParser(packet_in packet, out headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    state start {
        packet.extract(headers.ethernet);
        packet.extract(headers.metadata_export);
        transition accept;
    }
}

control RegisterObservationProcessing(inout headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    Register<bit<16>, bit<3>>(8) aligned_register;
    Register<bit<13>, bit<2>>(4) unaligned_register;

    action set_egress_port(bit<9> port) { metadata.system.egress_port = port; }
    action drop_packet() { metadata.system.egress_port = 9w0; }
    table l2_fwd {
        key = { headers.ethernet.dst_addr : exact; }
        actions = { set_egress_port; drop_packet; }
        size = 16;
        default_action = drop_packet();
    }

    apply {
        bit<3> selector;
        bit<13> unaligned_value;

        // The low three bits of the source MAC are the observation selector.
        // One packet reads each Register extern instance exactly once.  Eight
        // selector values cover aligned_register[0..7] and, via selector[1:0],
        // unaligned_register[0..3] without copying either Register array.
        selector = (bit<3>)headers.ethernet.src_addr;
        headers.observation.setValid();
        aligned_register.read(selector, headers.observation.aligned_value);
        unaligned_register.read((bit<2>)selector, unaligned_value);
        headers.observation.selector = (bit<16>)selector;
        headers.observation.unaligned_value = (bit<16>)unaligned_value;
        headers.observation.ingress_port = (bit<16>)metadata.system.ingress_port;
        headers.observation.packet_length = metadata.system.packet_length;
        headers.observation.reserved_0 = 0;
        headers.observation.reserved_1 = 0;
        headers.observation.reserved_2 = 0;
        headers.observation.reserved_3 = 0;
        headers.observation.reserved_4 = 0;
        headers.observation.reserved_5 = 0;
        headers.observation.reserved_6 = 0;
        headers.observation.reserved_7 = 0;
        headers.observation.reserved_8 = 0;
        headers.observation.reserved_9 = 0;
        headers.observation.reserved_10 = 0;
        l2_fwd.apply();
    }
}

control RegisterObservationDeparser(packet_out packet, in headers_t headers,
    inout metadata_t metadata, inout standard_metadata_t standard_metadata) {
    apply {
        packet.emit(headers.ethernet);
        packet.emit(headers.observation);
    }
}

XilinxPipeline(RegisterObservationParser(), RegisterObservationProcessing(),
    RegisterObservationDeparser()) main;
