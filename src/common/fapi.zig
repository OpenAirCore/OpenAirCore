//! Minimal SCF 5G FAPI message types shared by RAN/UE L1-L2 boundaries.

const std = @import("std");

/// Message types used on the L2-L1 FAPI interface.
pub const MessageType = enum {
    params_req,
    params_rsp,
    config_req,
    config_rsp,
    start_req,
    start_rsp,
    stop_req,
    stop_rsp,
    error_ind,
    slot_ind,
    dl_tti_req,
    ul_tti_req,
    ul_dci_req,
    tx_data_req,
    rx_data_ind,
    crc_ind,
    srs_ind,
    rach_ind,
    uci_ind,
};

/// Common header carried by FAPI messages.
pub const MessageHeader = struct {
    msg_type: MessageType,
    body_size: u32 = 0,
};

/// Slot indication sent from L1 to L2 every slot.
pub const SlotIndication = struct {
    node_idx: u32 = 0,
    cell_idx: u32 = 0,
    sfn: u16,
    slot: u16,
};

/// CRC indication sent from L1 to L2 after PUSCH/PUCCH decoding.
pub const CrcIndication = struct {
    rnti: u16,
    harq_id: u8,
    crc_ok: bool,
};

/// RACH indication sent from L1 to L2 after PRACH detection.
pub const RachIndication = struct {
    preamble_id: u8,
    timing_advance: u16,
};

/// UCI indication sent from L1 to L2.
pub const UciIndication = struct {
    rnti: u16,
    harq_ack_valid: bool = false,
    sr: bool = false,
    cqi: u8 = 0,
};

/// SRS indication sent from L1 to L2.
pub const SrsIndication = struct {
    rnti: u16,
    timing_advance: u16 = 0,
};

test "fapi header and indications keep expected fields" {
    const header = MessageHeader{ .msg_type = .slot_ind, .body_size = @sizeOf(SlotIndication) };
    try std.testing.expectEqual(MessageType.slot_ind, header.msg_type);
    try std.testing.expect(header.body_size > 0);

    const crc = CrcIndication{ .rnti = 0x4601, .harq_id = 0, .crc_ok = true };
    try std.testing.expect(crc.crc_ok);

    const rach = RachIndication{ .preamble_id = 1, .timing_advance = 0 };
    try std.testing.expectEqual(@as(u8, 1), rach.preamble_id);
}
