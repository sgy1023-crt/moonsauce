# MoonSauce 项目验收材料

## 已完成成果

- Header 全字段编解码、最多 255 行 COMNT、CP437 与 ASCII、损坏结构诊断。
- attach 创建、update 更新和 strip 安全移除。原始字节接口保留未知类型及历史填充。
- 五个 CLI 命令、人类和 JSON 输出、默认独占新路径、可执行的目录索引。
- 原创 ANSI 灯塔、ASCII 指南针和 NFO 目录笔记，附 MoonBit API 示例。
- Native、JS、Wasm-GC、Wasm 核心测试和 Node CLI 实测。Rust/Python 差分与 ACiD 字节布局核验。
- 公开 Git 开发记录和 Apache-2.0 许可证。[实际命令与结果](../VALIDATION.md) · [引用及依赖](../../THIRD_PARTY.md)

## 评委复现

独立项目可运行 `moon add sgy1023-crt/moonsauce@0.1.1`，在 `moon.pkg` 导入 `"sgy1023-crt/moonsauce" @sauce`，再运行[库示例](../../examples/library/main.mbt)核对元数据和主体字节。[Mooncakes 包与 API](https://mooncakes.io/docs/sgy1023-crt/moonsauce@0.1.1)

从仓库根目录运行。确保命令中的两个输出路径是新文件。

```sh
moon fmt --check
moon check --target js --deny-warn
moon test --target js --deny-warn
moon build --target js --deny-warn
moon run --target js examples/library
node _build/js/debug/build/cmd/moonsauce/moonsauce.js scan examples/artpack --json
node _build/js/debug/build/cmd/moonsauce/moonsauce.js inspect examples/artpack/beacon.ans --json
node _build/js/debug/build/cmd/moonsauce/moonsauce.js set examples/artpack/beacon.ans review.ans --author "Reviewer"
node _build/js/debug/build/cmd/moonsauce/moonsauce.js verify review.ans
node _build/js/debug/build/cmd/moonsauce/moonsauce.js strip review.ans review-payload.ans
python tests/cli_smoke.py _build/js/debug/build/cmd/moonsauce/moonsauce.js
git log --oneline --reverse
```

演示时先展示索引中的三种源文件和注释摘要，然后更新灯塔文件的作者。再次 inspect 可确认新署名，strip 输出只含作品主体。烟雾测试逐字节验证更新范围及旧输出路径保护。差分测试先比较 Rust 和 MoonSauce 的完整输出，再让 Python 读取固定 Header，并验证不同工具在四类异常上的行为。可按[差分复现步骤](../TESTING.md#differential-checks)执行。

核心 API 可从 [导出的接口](../../pkg.generated.mbti) 查看。推荐展示 `parse`、`Header::raw`、`Record::with_comments`、`validate`、`update` 和 `strip`。

## 能力边界

CLI 已在 Windows 和 Ubuntu（WSL）实测。它一次读取一个完整文件，检测到尺寸或修改时间在读取期间变化时返回 I/O 错误，输出目录需支持硬链接。兼容模式处理有明确尺寸证据的缺失 EOF，其余有歧义的文件可读取诊断。格式历史编码、自动识别和无校验和的限制见[格式说明](../FORMAT.md)。

扫描与默认验证采用严格策略。旧文件若将尾部 Ctrl-Z 计入 FileSize，可用 `strip INPUT OUTPUT --keep-eof` 保留该字节。无足够证据时拒绝写出。路径使用 UTF-8。[公开仓库](https://github.com/sgy1023-crt/moonsauce) · [双平台 CI](https://github.com/sgy1023-crt/moonsauce/actions/workflows/ci.yml)
