# OpenAirCore

OpenAirCore 是一个使用 Zig 0.17.1 组织的 5G 核心网、基站和终端开源框架。目录和模块划分参考 O5G 的 `o5gcn`、`o5gran`、`o5gue`，但采用 Zig 的模块、显式所有权、错误联合和同文件测试方式。

## 目录结构

```text
src/
├── common/                 # 跨子系统共享基础模块
│   ├── lifecycle.zig       # 统一 init/start/stop/deinit 生命周期
│   ├── component.zig       # 轻量生命周期组件模板
│   ├── message.zig         # 泛型 FIFO 消息队列
│   ├── thread.zig          # 可启动/停止/join 的真实 OS 线程工作器
│   ├── types.zig           # PLMN、SFN/Slot、IPv4、ID 等基础类型
│   ├── fapi.zig            # SCF 5G FAPI 消息类型骨架
│   └── mod.zig
├── cn/                     # 核心网（对应 o5gcn）
│   ├── cn.zig              # CN 顶层上下文
│   ├── amf/mod.zig         # AMF
│   ├── smf/mod.zig         # SMF
│   ├── upf/mod.zig         # UPF
│   └── app/main.zig
├── ran/                    # 基站（对应 o5gran）
│   ├── ran.zig             # RAN 顶层上下文
│   ├── l1/                 # DL/UL 下行与上行处理框架
│   ├── l2/                 # SDAP/PDCP/RLC/MAC/调度器/L1/L3 接口
│   ├── l3/                 # NBM/CellM/UEM/消息构建器
│   ├── lcore/              # RAN 内部消息类型
│   └── app/main.zig
└── ue/                     # 终端（对应 o5gue）
    ├── ue.zig              # UE 顶层上下文
    ├── l1/                 # DL/UL 下行与上行处理框架
    ├── l2/                 # L1/L3 接口适配
    ├── l3/                 # UE 管理
    ├── nas/                # NAS
    ├── lcore/              # UE 内部消息类型
    └── app/main.zig
```

## 设计约定

- 每个子系统由顶层上下文（`Cn` / `Ran` / `Ue`）显式拥有全部子组件，不使用 C 风格全局变量。
- 组件统一使用 `common.lifecycle.Lifecycle` 管理 `init -> start -> stop -> deinit` 状态迁移。
- 线程统一由 `common.thread.Worker` 管理：使用 `std.Thread.spawn` 创建真实 OS 线程，通过原子停止标志退出并 `join()`；组件可在停止后重新启动线程。`deinit()` 会兜底停止并 join 正在运行的线程。
- 层间消息使用 `common.message.Queue(T)` 或 `lcore/messages.zig` 中的类型化消息定义。
- L2/L1 接口以 `common.fapi` 作为共享 FAPI 类型入口。
- 可复用逻辑放在对应文件并通过 `test` 块验证；测试与实现位于同一源文件中。

## 线程映射

| 子系统 | 线程任务（对应 O5G） |
| --- | --- |
| CN | `AMF_Task`、`SMF_Task`、`UPF_Task` |
| RAN L1 | `RAN_L1_Task` |
| RAN L2 | `RAN_L2_L1I_UL_Task`、`RAN_L2_L1I_DL_Task`、`RAN_L2_L3I_Task`、`RAN_L2_FS_0_UL_HI_Task`、`RAN_L2_FS_0_DL_HI_Task`、`RAN_L2_FS_0_UL_LO_Task`、`RAN_L2_FS_0_DL_LO_Task`、`RAN_L2_FS_0_MSCH_SCH_Task`、`RAN_L2_FS_0_MSCH_ALG_Task` |
| RAN L3 | `RAN_L3_Task` |
| UE L1 | `UE_L1_Task` |
| UE L2 | `UE_L2_UL_Task`、`UE_L2_DL_Task`、`UE_L2_L1I_UL_Task`、`UE_L2_L1I_DL_Task`、`UE_L2_L3I_Task` |
| UE L3 / NAS | `UE_L3_Task`、`UE_NAS_Task` |

线程随组件的 `start()` 创建，随 `stop()` 退出并 join；顶层 `Cn` / `Ran` / `Ue` 按协议栈顺序启动、逆序停止，启动失败时回滚已启动的组件。

## 构建和测试

```bash
zig build              # 编译 cn / ran / ue
zig build run-cn       # 运行 CN
zig build run-ran      # 运行 RAN
zig build run-ue       # 运行 UE
zig build test         # 运行 common/cn/ran/ue 模块测试
```

当前框架为 Zig 初始骨架：协议算法和外部接口（NGAP/NG-U、F1/FAPI、RRC/NAS、射频/网络 I/O 等）后续在对应模块内实现。
