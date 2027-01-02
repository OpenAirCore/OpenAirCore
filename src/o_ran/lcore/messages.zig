//! RAN local-core message definitions for inter-layer communication.

const common = @import("common");

/// Message types exchanged between RAN L2 and L1.
pub const L1ApiMessageType = enum {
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

/// Message types exchanged between RAN L3 and L2.
pub const L3L2MessageType = enum {
    config_req,
    config_rsp,
    start_req,
    start_rsp,
    mib_tx_req,
    mib_tx_rsp,
};

/// Intra-layer indication types.
pub const IndicationType = enum {
    tti,
    node_b_fsm_event,
    cell_fsm_event,
    ue_fsm_event,
    l2_tti,
    l1_rsp,
};

/// Common RAN message header.
pub const MessageHeader = struct {
    msg_type: u32,
    body_size: u32 = 0,
};

/// FAPI slot indication alias used by the RAN L1/L2 boundary.
pub const SlotIndication = common.fapi.SlotIndication;
