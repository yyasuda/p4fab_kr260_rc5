#include <core.p4>
#include <xsa.p4>

struct p4fab_user_metadata_t {
    bit<64> ingress_timestamp;
}

struct system_metadata_t {
    bit<9>  egress_port;
    bit<9>  ingress_port;
    bit<16> packet_length;
}

struct metadata_t {
    p4fab_user_metadata_t user;
    system_metadata_t system;
}

header ethernet_header_t {
    bit<48> dst_addr;
    bit<48> src_addr;
    bit<16> ether_type;
}

header metadata_export_header_t {
    bit<16> ingress_port;
    bit<16> packet_length;
    bit<64> ingress_timestamp;
}

struct headers_t {
    ethernet_header_t ethernet;
    metadata_export_header_t metadata_export;
}

parser ThreeWayRouteParser(
    packet_in packet,
    out headers_t headers,
    inout metadata_t metadata,
    inout standard_metadata_t standard_metadata
) {
    state start {
        packet.extract(headers.ethernet);
        packet.extract(headers.metadata_export);
        transition accept;
    }
}

control ThreeWayRouteProcessing(
    inout headers_t headers,
    inout metadata_t metadata,
    inout standard_metadata_t standard_metadata
) {
    action set_egress_port(bit<9> port) {
        // RM-B's intentional datapath difference: swap the J10A/J10B
        // one-hot masks (1 and 2).  The action/table ABI remains unchanged.
        metadata.system.egress_port = port ^ 9w3;
    }

    action drop_packet() {
        metadata.system.egress_port = 9w0;
    }

    table l2_fwd {
        key = {
            headers.ethernet.dst_addr : exact;
        }
        actions = {
            set_egress_port;
            drop_packet;
        }
        size = 16;
        default_action = drop_packet();
    }

    apply {
        headers.metadata_export.ingress_port = (bit<16>)metadata.system.ingress_port;
        headers.metadata_export.packet_length = metadata.system.packet_length;
        headers.metadata_export.ingress_timestamp = metadata.user.ingress_timestamp;
        l2_fwd.apply();
    }
}

control ThreeWayRouteDeparser(
    packet_out packet,
    in headers_t headers,
    inout metadata_t metadata,
    inout standard_metadata_t standard_metadata
) {
    apply {
        packet.emit(headers.ethernet);
        packet.emit(headers.metadata_export);
    }
}

XilinxPipeline(
    ThreeWayRouteParser(),
    ThreeWayRouteProcessing(),
    ThreeWayRouteDeparser()
) main;
