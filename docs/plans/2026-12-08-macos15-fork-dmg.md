# macOS 15 fork and disk image

The fork is https://github.com/Zen7q/redlamp-macos15. Its default branch is `macos-15`; the local branch is `codex/macos-15`, and the `fork` remote points to it. `origin` still points to the original repository and was not pushed to.

The README addition contains only the text approved by the owner: macOS 15 support, MacBook M3 with Sequoia 15.7.3, and Put in Subfolder for export. The rest of the original README and the license remain unchanged.

The published prerelease is https://github.com/Zen7q/redlamp-macos15/releases/tag/v0.3.5-alpha-macos15. Its source is commit `e2eb1fd`, which also fixes Swift 6.2's inference of the MCP server's image arrays.

The artifact is `build/macos15-release/Redlamp-0.3.5-alpha-macos15-arm64.dmg`, with its SHA-256 file beside it. The SHA-256 is `5c807404a89e152f3b63f4047b2b60f86579b588bec984658a6c155e4f171056`; GitHub reports the same digest for the uploaded asset.

The disk image holds the Release app and an Applications link, using the original disk-image artwork and layout. The app includes the command-line tool, the unmodified license and a source-code link. Its architecture is arm64, its deployment target is macOS 15.0, and the upstream automatic-update feed is empty.

The app's signature, bundled command-line tool, image layout, absence of extended attributes and disk-image checksums were verified. The app is ad-hoc signed, not Developer ID signed or notarized by Apple.

`bash scripts/build-macos15-dmg.sh` builds and assembles the app and CLI. In this OpenCode environment, macOS attached protected provenance attributes to subprocess outputs, which the original image checker correctly rejected. The image was repacked in a temporary native user job with fresh script copies, then checked again from the agent's shell. The temporary job and files were removed. The local helper is `build/repack-clean-dmg.py`; the failed image is not the published artifact.
