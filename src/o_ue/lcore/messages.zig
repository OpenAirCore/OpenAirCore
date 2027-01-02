//! UE local-core message definitions for inter-layer communication.

const common = @import("common");

/// Message types exchanged between UE L2 and L1.
pub const L1ApiMessageType = enum {
    config_req,
    config_rsp,
    sync_req,
    sync_rsp,
    stop_req,
    stop_rsp,
    error_ind,
    slot_ind,
    dl_tti_req,
    ul_tti_req,
    dci_ind,
    tx_data_req,
    rx_data_ind,
    crc_ind,
    srs_ind,
    ssb_ind,
    uci_ind,
};

/// Message types exchanged between UE L3 and L2.
pub const L3L2MessageType = enum {
    config_req,
    config_rsp,
    start_req,
    start_rsp,
    mib_rx_ind,
};

/// Intra-layer indication types.
pub const IndicationType = enum {
    tti,
    ue_fsm_event,
    l2_tti,
    l1_rsp,
};

/// Common UE message header.
pub const MessageHeader = struct {
    msg_type: u32,
    body_size: u32 = 0,
};

/// FAPI slot indication alias used by the UE L1/L2 boundary.
pub const SlotIndication = common.fapi.SlotIndication;
