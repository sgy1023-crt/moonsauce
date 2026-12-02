# MoonSauce

**项目简介**　MoonSauce 是一个用 MoonBit 编写的 SAUCE00 元数据工具库和命令行工具。它从 ANSI、ASCII、NFO 等艺术文件尾部提取署名和注释，支持编辑、索引和安全移除。

**项目方向与通用性**　基础软件 · 文件格式工具。核心接受字节视图，适用于各类 SAUCE00 文件，可嵌入 MoonBit 档案或批处理工具。已验证 Native、JS、Wasm-GC 和 Wasm。

**预期使用场景**

1. **整理艺术档案**：档案维护者将一批 ANSI、ASCII 和 NFO 文件放入同一目录，执行 `scan --json` 提取标题、署名和注释摘要，得到可导入档案系统的 JSON 索引。
2. **更正作品署名**：作者或维护者用 `inspect` 查看现有署名，再用 `set` 将更正写到新文件，保留作品主体、未编辑字段和旧文件。
3. **导入历史作品**：导入工具先用 `verify` 检查来源文件。边界明确时，用 `strip` 提取主体供渲染或存档。有歧义时，输出诊断供人工处理。

**核心功能**　识别并读写完整 SAUCE00 Header 和最多 255 行 COMNT 注释，支持 CP437／ASCII、原始字段和结构化诊断。提供 `inspect`、`verify`、`set`、`strip`、`scan`，并以 Rust／Python 差分测试核对字节保留。

**项目来源与许可**　原创实现，采用 Apache-2.0。遵循 [ACiD SAUCE Revision 5](https://www.acid.org/info/sauce/sauce.htm)，使用 [icy_sauce](https://docs.rs/icy_sauce/0.4.0/icy_sauce/) 和 [tehmaze/sauce](https://pypi.org/project/sauce/1.4/) 做独立互操作测试。

**GitHub 仓库**　[sgy1023-crt/moonsauce](https://github.com/sgy1023-crt/moonsauce)。
