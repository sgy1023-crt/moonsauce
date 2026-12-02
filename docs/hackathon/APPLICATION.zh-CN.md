# MoonSauce 项目申报填写稿

- **项目名称**　MoonSauce · MoonBit SAUCE00 艺术文件元数据工具库
- **实现语言**　MoonBit
- **开源许可证**　Apache-2.0
- **公开仓库**　提交前填写经参赛者确认的公开仓库地址

## 项目简介

MoonSauce 提供 SAUCE00 艺术文件元数据库和命令行工具。它可以读写作品标题、作者、组织、日期、类型、扩展字段及 COMNT 注释，诊断损坏或有歧义的文件尾部，并在确认主体边界后更新或移除元数据。CLI 可以将一组 ANSI、ASCII 和 NFO 文件整理为 JSON 索引。

## 问题与用户

复古艺术作者和档案维护者经常需要从文件内提取署名，或者修正某份历史作品的索引。SAUCE 使用固定宽度字节字段、历史编码与尾部标记。按普通文本重写文件，或找到最后一个 Ctrl+Z 后直接截断，都可能改坏主体。项目面向艺术档案整理者、复古工具作者，以及需要在 MoonBit 程序中读取此类元数据的维护者。

查重覆盖 Mooncakes、近期包与 MoonBit 公开组织。相邻的 ansi-guard 与 Ghostty 分别处理终端转义序列和终端状态。MoonSauce 提供尾部元数据管理，核心可嵌入不同 MoonBit 后端。[查重证据](../RESEARCH.md)

## 技术方案

- 纯 MoonBit 核心按 ACiD Revision 5 处理 128 字节 Header、COMNT 与 CP437，保存历史原始字段。
- 统一的边界判定用于 verify、更新和移除。FileSize、EOF 和 COMNT 出现冲突时，返回带偏移的诊断。
- Node CLI 提供 inspect、verify、set、strip、scan。修改发布到独占新路径，扫描可生成 JSON。
- 固定夹具、固定种子测试与 Rust/Python 差分核对字段、注释和主体字节。[格式、架构和测试](../FORMAT.md)

## 开发计划与成果

计划阶段包括查重和规范核实、核心实现、CLI 和示例、差分测试与独立审查。上述工程阶段已在本地完成，Git 记录对应实际开发顺序。申报后由评委根据仓库内的复现命令检查构建、位宽和编码、保守移除、目录索引、差分结果及许可证。[验收材料](ACCEPTANCE.zh-CN.md)

参考 [ACiD Revision 5](https://www.acid.org/info/sauce/sauce.htm)、[icy_sauce](https://docs.rs/icy_sauce/0.4.0/icy_sauce/) 和 [tehmaze/sauce](https://pypi.org/project/sauce/1.4/)。参赛者应在正式提交前确认当前赛季、填写账号和公开地址。
