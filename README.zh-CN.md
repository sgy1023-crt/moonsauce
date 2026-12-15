# MoonSauce

[English](README.md)

MoonSauce 是一个 MoonBit 库与命令行工具，用于读取、更新、验证和移除 ANSI、ASCII 及其他艺术文件的 SAUCE00 元数据。整理艺术档案时，可以批量提取标题、作者、组织和注释，也可以更正署名，并在边界可确认时恢复逐字节一致的原始作品。

SAUCE 把 128 字节记录和可选的 COMNT 注释放在文件尾部。MoonSauce 支持全部 Header 字段、最多 255 行注释、CP437 与 ASCII、原始字段访问和带偏移的诊断。ansi-guard 和 Ghostty 处理终端序列或终端状态。MoonSauce 处理文件尾部元数据。[查重记录](docs/RESEARCH.md)

## 安装库

在已有 MoonBit 项目中安装 [Mooncakes 上的 MoonSauce](https://mooncakes.io/docs/sgy1023-crt/moonsauce@0.1.1)。

```sh
moon add sgy1023-crt/moonsauce@0.1.1
```

在使用方的 `moon.pkg` 的 `import` 块内加入 `"sgy1023-crt/moonsauce" @sauce`，即可按[库示例](examples/library/main.mbt)调用。

## 从源码运行

安装 [MoonBit 1.0 RC 或更新版本](https://www.moonbitlang.com/download) 与 Node.js 20.10 及以上版本。首次使用可按下面的命令检出、构建和运行。

```sh
git clone https://github.com/sgy1023-crt/moonsauce.git
cd moonsauce
moon build --target js --deny-warn
moon run --target js examples/library
node _build/js/debug/build/cmd/moonsauce/moonsauce.js scan examples/artpack --json
```

索引示例使用三份自制的 ANSI、ASCII、NFO 作品。另一个 MoonBit 项目可以通过 [MoonBit 工作区](https://docs.moonbitlang.com/en/latest/toolchain/moon/workspace.html) 使用本地检出，具体配置见英文 README。

## 命令行

```sh
node _build/js/debug/build/cmd/moonsauce/moonsauce.js inspect examples/artpack/beacon.ans --json
node _build/js/debug/build/cmd/moonsauce/moonsauce.js verify examples/artpack/beacon.ans
node _build/js/debug/build/cmd/moonsauce/moonsauce.js set examples/artpack/beacon.ans updated.ans --title "Harbor Beacon" --comment "Catalogued"
node _build/js/debug/build/cmd/moonsauce/moonsauce.js strip updated.ans payload.ans
```

`set` 可创建或修改元数据。重复给出 `--comment` 来替换整组注释，使用 `--clear-comments` 清空。输出文件必须使用新路径，文件系统须支持硬链接。退出码 0 表示成功，1 表示单文件操作未找到 SAUCE，2 表示参数或 I/O 错误，3 表示无效结构、边界歧义或编辑失败。扫描仅检查当前目录中受支持扩展名的常规文件。

扫描沿用 `verify` 的严格判断。即使不允许移除，也可用 `inspect` 查看可读字段和诊断。若旧文件的 FileSize 把末尾的 Ctrl-Z 计入长度，可用 `strip INPUT OUTPUT --keep-eof` 或 `strip_keep_eof` 保留元数据之前的全部字节，包括该 Ctrl-Z。此选项要求长度相符，不能与 `--compatible` 合用。

请使用 UTF-8 路径。POSIX 下按系统规则解析目录符号链接及其后的 `..`。若扫描中的常规文件名或解析后的目录不能表示为 UTF-8，命令会返回 I/O 错误并显示有关字节的十六进制值。

核心入口有 `parse`、`validate`、`encode`、`attach`、`update`、`strip`、`get_payload`。用 `Header::raw` 读固定宽度原始字节，用 `Header::text` 和 `Header::number` 读解码后的值。见[可运行示例](examples/library/main.mbt)。

严格模式同时使用 EOF 与 FileSize 确认截断位置。给 `verify`、`set` 或 `strip` 加 `--compatible`，可以处理 FileSize 正好等于元数据起点且缺少分隔符的旧文件。歧义会返回诊断。CLI 按完整文件读取，核心以 `BytesView` 返回已确认的主体范围。[格式与兼容策略](docs/FORMAT.md)

核心已在 Native、JS、Wasm-GC、Wasm 上运行测试，CLI 已在 Windows 和 Ubuntu（WSL）的 Node.js 环境验证。[测试方法](docs/TESTING.md) · [验证记录](docs/VALIDATION.md) · [Apache-2.0 许可证](LICENSE)
