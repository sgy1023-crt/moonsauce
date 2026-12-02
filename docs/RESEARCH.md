# Research and collision check

Checked 2026-12-02. This is a check of public evidence available on that date.

| Surface | Query or coverage | Result |
| --- | --- | --- |
| Mooncakes registry | `moon search --json --limit 12 <term>` for SAUCE, SAUCE00, COMNT, ACiD, artpack, ANSI metadata, nfo and cp437 | SAUCE, SAUCE00 and nfo returned no modules. The broader terms returned spelling matches, terminal code or an unrelated copybook package. |
| Recent Mooncakes packages | [Modules API](https://mooncakes.io/api/v0/modules?recent=100&new=100&popular=0), 100 recent and 100 new entries | Searched names, descriptions and keywords for format, art and terminal terms. The relevant match was a Ghostty binding. |
| GitHub public repositories | `sauce language:MoonBit`, `SAUCE00 MoonBit`, `COMNT MoonBit`, `artpack MoonBit` | Zero repository matches. Broader ANSI, ASCII art and Ghostty queries surfaced terminal/UI tools and an art example. |
| MoonBit organizations | [moonbitlang](https://github.com/orgs/moonbitlang/repositories?q=sauce) and [moonbit-community](https://github.com/orgs/moonbit-community/repositories?q=sauce) | Filtered the names and descriptions of 94 official and 365 community repositories via the GitHub API. No SAUCE, COMNT or artpack repository surfaced. |

Adjacent projects include [ansi-guard](https://github.com/SongYZZZ/moonansi-guard) for filtering ANSI escape sequences, the [Ghostty MoonBit port](https://github.com/moonbit-community/tonyfettes-ghostty) for terminal parsing/state and [libghostty](https://mooncakes.io/docs/mizchi/libghostty@0.1.1) for a terminal binding. [Flate's ZIP package](https://mooncakes.io/docs/moonbit-community/flate/zip) handles ZIP archive metadata. MoonSauce handles the format-specific trailer on arbitrary bytes without interpreting artwork. The search found no public project with directly overlapping scope. Registry and repository searches have limited coverage of unpublished code and code contents.

The [ACiD Revision 5 specification](https://www.acid.org/info/sauce/sauce.htm) defines the record, COMNT, EOF and text conventions. [icy_sauce 0.4.0](https://docs.rs/icy_sauce/0.4.0/icy_sauce/), [tehmaze/sauce 1.4](https://pypi.org/project/sauce/1.4/) and an independently structured binary layout serve as references and test oracles. Rust checks the header and comment lines. The Python reader interprets the header, exposes its comment count and uses Latin-1 for text, so its adapter reinterprets the original bytes as CP437. The Elixir site was unavailable via the initial web fetch and was not needed for differential testing.

The public [MoonBit hackathon page](https://moonbitlang.github.io/Hackathon2026/) still showed the November season during this check. Confirm the December call, eligibility and reward terms with the organizer before submission.
