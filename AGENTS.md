# AGENTS.md

## 项目概览

这是一个使用 Zig 0.17.1 初始化的工程，包名为 `OpenAirCore`。项目包含核心网、基站和终端三个子系统。

- `build.zig`：构建脚本，定义 `cn`/`ran`/`ue` 可执行文件、运行步骤和测试步骤。
- `build.zig.zon`：Zig 包元数据和依赖配置。
- `src/o_cn/app/main.zig`：核心网应用入口。
- `src/o_ran/app/main.zig`：基站应用入口。
- `src/o_ue/app/main.zig`：终端应用入口。

### 子系统与语言边界

- `cn`：核心网，使用 Go 语言实现。
- `ran`：基站，L3 使用 Go 语言实现，其他部分使用 Zig 语言实现。
- `ue`：终端，L3 使用 Go 语言实现，其他部分使用 Zig 语言实现。

新增代码应放在对应子系统目录中，并遵守该子系统的语言边界。跨子系统复用接口时，应明确接口定义和数据格式，避免隐式依赖实现细节。

## 开发命令

在仓库根目录执行：

```bash
zig build          # 编译 cn/ran/ue
zig build run-cn   # 编译并运行核心网应用
zig build run-ran  # 编译并运行基站应用
zig build run-ue   # 编译并运行终端应用
zig build test     # 运行全部测试
```

项目当前要求 Zig `0.17.1` 或更高版本。添加依赖时使用 Zig 包管理器，并将依赖配置写入 `build.zig.zon`。

## 修改约定

- 遵循现有 Zig 代码风格，保持格式清晰，使用有意义的命名。
- 公共函数和类型应添加文档注释。
- 新增功能应同时添加测试；修改行为后应更新相关测试。
- 可复用的逻辑放在对应子系统的模块中；各子系统应用入口分别位于 `src/o_cn/app/main.zig`、`src/o_ran/app/main.zig`、`src/o_ue/app/main.zig`。
- 不要提交 `.zig-cache/` 或 `zig-out/` 生成目录。

## 提交前检查

完成修改后至少运行：

```bash
zig build
zig build test
git status --short
```

提交前确认没有将构建产物、凭据或无关文件加入版本控制。
