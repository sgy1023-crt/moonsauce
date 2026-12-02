# References and test dependencies

MoonSauce is an original implementation of [ACiD's SAUCE Revision 5](https://www.acid.org/info/sauce/sauce.htm). The encoding table is the standard byte-to-code-point correspondence, cross-checked against [Microsoft's published CP437 mapping](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/PC/CP437.TXT). The project does not distribute the upstream specification or mapping file.

The runtime uses the MoonBit standard library and the Node.js built-in modules for the CLI host. External reference implementations are fetched solely when running the differential suite. The repository includes its own adapters, version metadata and generated Cargo lockfile.

| Reference package | Distribution license |
| --- | --- |
| [icy_sauce 0.4.0](https://crates.io/crates/icy_sauce/0.4.0) | Apache-2.0, per the crate LICENSE |
| [tehmaze/sauce 1.4](https://github.com/tehmaze/sauce) | LGPL, per the module declaration. The wheel does not specify a version. |

The artwork under `examples/artpack` and generated test payloads are original fixtures distributed under the project license.
