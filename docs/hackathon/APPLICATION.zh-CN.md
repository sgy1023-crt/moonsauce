## MoonSauce 项目申报书

**基本信息**

- 项目名称：MoonSauce · MoonBit SAUCE00 艺术文件元数据工具库
- GitHub 仓库：[sgy1023-crt/moonsauce](https://github.com/sgy1023-crt/moonsauce)
- 项目方向：MoonBit 基础软件 / 二进制文件元数据管理
- 是否为移植项目：否，原创实现
- 项目许可证：Apache-2.0

**项目简介**

SAUCE00 是一种把标题、署名和注释保存在艺术文件末尾的元数据格式。MoonSauce 提供纯 MoonBit 核心库和 Node.js CLI，供档案维护者批量整理 ANSI、ASCII、NFO 等作品，也供开发者在 MoonBit 程序中校验和处理采用 SAUCE00 的其他文件。核心 API 接受字节视图，可嵌入档案工具和批处理流程。

**预期使用场景**

1. **整理艺术档案**：维护者用 `scan --json` 扫描一批作品，提取标题、作者和注释摘要，生成可导入档案系统的 JSON 索引。
2. **更正作品署名**：作者用 `inspect` 查看记录，再用 `set` 把更正写到新文件，保留旧文件、作品主体及未编辑字段。
3. **导入历史作品**：导入工具用 `verify` 检查尾部结构。边界可确认时，用 `strip` 输出原始作品供渲染或入库。有歧义时，按诊断定位问题。

**核心功能范围**

- 读写完整的 128 字节 SAUCE00 Header 和最多 255 行 COMNT 注释，提供 CP437／ASCII 编解码和原始字段访问。
- 支持创建、更新和安全移除元数据。结合 EOF、FileSize 和注释块验证主体边界，保留未知字段和主体字节。
- 提供五个 CLI 命令和三种原创艺术文件示例。核心已在 Native、JS、Wasm-GC 和 Wasm 上验证，Ubuntu 和 Windows 的 CLI 及打包测试通过。

**规范与参考说明**

按 [ACiD SAUCE Revision 5](https://www.acid.org/info/sauce/sauce.htm) 实现。独立使用 Rust [icy_sauce](https://docs.rs/icy_sauce/0.4.0/icy_sauce/) 和 Python [tehmaze/sauce](https://github.com/tehmaze/sauce) 进行差分测试，8 组检查通过。两者均为测试依赖。
