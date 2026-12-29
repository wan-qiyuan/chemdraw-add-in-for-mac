English | [简体中文](README_CN.md)

<div align="center">

![ChemDraw Add-in for Mac — Draw, paste, and edit again.](assets/banner.svg)

# ChemDraw Add-in for Mac (Windows-Parity Fork)

[Download latest release](https://github.com/wan-qiyuan/chemdraw-add-in-for-mac/releases/latest) · [Installation guide](docs/installation.md) · [Changelog](CHANGELOG.md) · [Quick start and FAQ](docs/editable-chemdraw-office-mac.md) · [Upstream repository](https://github.com/BoeingART/chemdraw-add-in-for-mac)

</div>

**Windows-parity true-vector editable ChemDraw structures in Microsoft Word, PowerPoint and Excel for Mac.**

This fork builds on [BoeingART/chemdraw-add-in-for-mac](https://github.com/BoeingART/chemdraw-add-in-for-mac) `v2.1.1` (Apache License 2.0) to close the remaining fidelity and cross-platform interoperability gaps with native 64-bit ChemDraw OLE on Windows.

## Windows-Parity Edition (based on 2.1.1)

- **Pure-Swift Dual EMF / EMF+ vector engine:** replaces upstream's 1024 px (~177 PPI) Word PNG previews with a native vector encoder emitting both classic GDI EMF and floating-point ARGB EMF+ from ChemDraw's vector PDF output (with outlined glyphs for zero font-substitution risk). Exported PDFs from Mac Word, Mac PowerPoint and Windows PowerPoint are pure vector paths (`0` raster images).
- **Mac Office rounded-box shadows & winding fix:** Mac Office ignores EMF+, collapses non-rectangular `EMR_SELECTCLIPPATH` records to their bounding rectangles, and ignores `ALTERNATE` fill mode. Paths are now explicitly closed, geometrically intersected against all clip holes, and winding-normalized prior to encoding (`0` clip records emitted), eliminating solid-grey box occlusion while preserving crisp exterior drop shadows, solid arrowheads and 2 pt safe margins.
- **100% physical bond geometry & scale preservation:** new pastes use true ACS-1996 physical dimensions in points (auto-fitting Word drawings wider than the `415.3 pt` A4 printable column); subsequent edits preserve the existing display-to-intrinsic ratio so adding substituents never compresses bond lengths. CDX view/zoom metadata is ignored during conflict detection to prevent false edit-conflict warnings and 0.01 mm save drift.
- **Windows 64-bit & 32-bit OLE interoperability:** fresh objects default to 64-bit `ChemDraw_x64.Document.6.0` (`CompObj`), while edits to legacy 32-bit documents retain `ChemDraw.Document.6.0` and all unknown streams. PowerPoint `\x02OlePres000` streams use standard `WMFC` (WMF-wrapped EMF) encoding, verified across 5 live Windows 11 Word/PowerPoint OLE activation scenarios launching 64-bit ChemDraw Professional.
- **ChemDraw 25 windowless SDK rendering:** extends isolated SDK detection beyond `26.` to support ChemDraw 25 without flashing windows (`0.02–0.05 s` per structure).
- **External-volume Office (AppPorts) & Native-Only security profile:** resolves real Microsoft Office bundles behind `/Applications` launch stubs on external volumes; disables the Office.js taskpane, `localhost` listener, `trustRoot` root certificate installation and background auto-updater by default (opt-in via environment variables).
- **Zero-dependency universal builds:** adds a sudo-free Swift CLT `SwiftBridging` VFS overlay and native AppKit icon generation (no Inkscape required), with `CFM_CODESIGN_IDENTITY` support for stable local signing.

### Verified Environment

This edition has been built and verified end-to-end (370+ automated checks, live Mac Word/PowerPoint vector PDF visual inspection, and live Windows 11 GDI+ / OLE activation) on the following environment:

| Component | Verified Version / Notes |
|---|---|
| **OS & Hardware** | macOS `27.3.1` (`Build 26C91`), Apple M4 (`arm64`) |
| **Toolchain** | Apple Swift `6.0.2` (`swiftlang-6.0.2.1.2`, Command Line Tools) |
| **ChemDraw for Mac** | `25.0.2.7` (windowless private SDK vector rendering verified) |
| **Microsoft Word for Mac** | `16.103.2` (`16.103.25112216`, external-volume AppPorts verified) |
| **Microsoft PowerPoint for Mac** | `16.109.2` (`16.109.26052523`, external-volume AppPorts verified) |
| **Microsoft Excel for Mac** | `16.103.2` (`16.103.25112216`, external-volume AppPorts verified) |
| **Windows Cross-Platform VM** | Parallels Desktop `27.0.3` (`58680`) · Windows 11 (`ARM64`) · Microsoft Word / PowerPoint for Windows · 64-bit ChemDraw Professional `25.0.2.14` (`ChemDraw_x64.Document.6.0`) |

## Version 2.1.1

- **Word** now opens structures embedded by 64-bit ChemDraw for Windows. Double-click a structure to edit it, then save in ChemDraw to update the original Word document.
- **PowerPoint** now pastes structures when the add-in and PowerPoint use different paths for the same temporary file. This fixes error -2700 in that case.

## Version 2.1.0

- **Performance** improvements reduce background file reads, Office polling and repeated slide scans when opening or saving ChemDraw structures in PowerPoint.
- **Object IDs** now distinguish copied ChemDraw structures in PowerPoint. Double-click the original or a copy to edit it. Saving updates only the selected object.

## Version 2.0.4

After you drag a corner to resize an embedded ChemDraw structure in Word, editing and saving it in ChemDraw now preserves the width you chose in Word. [#6](https://github.com/BoeingART/chemdraw-add-in-for-mac/issues/6)

## Version 2.0.3

Reduces background Spotlight activity by removing recurring Spotlight queries from ChemDraw installation checks.

## Version 2.0.2

Paste and open structures in PowerPoint presentations that contain completely empty slides. This fixes error -1708 reported in [issue #4](https://github.com/BoeingART/chemdraw-add-in-for-mac/issues/4).

## Version 2.0.1

**2.0.1 is the first stable release in the 2.0 series**, published on 11 November 2026. Its code and documentation are synchronized to [`main`](https://github.com/BoeingART/chemdraw-add-in-for-mac/tree/main); the [`2.0.1` tag](https://github.com/BoeingART/chemdraw-add-in-for-mac/tree/2.0.1) records the released code.

- **Native ChemDraw OLE:** paste CDX structures into Word, PowerPoint and Excel as native OLE objects, and edit existing embedded ChemDraw structures. CDXML and older drawings use the vector-carrier compatibility path.
- **Save and continue editing:** Command-S and menu Save synchronize the saved structure and preview to the original Office document. New, unsaved documents are supported; synchronization preserves subsequent input and tracks the original target when switching documents or using Save As.
- **PowerPoint:** edit structures inside groups while retaining companion pictures, cropping, captions and stacking order. Identical copies pasted into a presentation can now be opened and edited independently; saving updates the selected copy.
- **Word:** update the drawing in its original range, with hidden save staging to prevent temporary window flashes, duplicate drawings and layout shifts. Save and recovery checks include Track Changes.
- **In-app updates:** fix the processor architecture check that interrupted installation, allowing the application to be replaced and reopened automatically.

Word and PowerPoint have application-level paste, open and save validation records. Excel's native OLE implementation has file-format and transaction checks; application testing with Excel installed remains pending. See the [Word and Excel results](docs/word-excel-native-ole-results.md), [Word save results](docs/word-ole-in-place-results.md) and [PowerPoint OLE results](docs/ole-save-performance-results.md).

## Demo

![ChemDraw Add-in for Mac demo](assets/demo.gif)

## Install and configure

Requires **macOS 12 or later**, **ChemDraw** and **Office for Mac**, installed and activated separately. Word, PowerPoint and Excel are supported.

1. Download the universal DMG from the [latest release](https://github.com/wan-qiyuan/chemdraw-add-in-for-mac/releases/latest), open it, and drag the app into **Applications**. It supports Apple Silicon and Intel Macs. When replacing an older version, finish the current structure edit and quit the add-in first.
2. Open the installed app. First-run **Add-in Setup** checks file access for Word, PowerPoint and Excel, Accessibility, and paste-helper readiness. Only installed Office hosts are required.
3. Allow the requested access. Setup registers the add-ins, verifies writing and read-back, and starts the helper automatically. Click **Done** when ready.
4. For later updates, choose **Check for Updates** from the menu bar. After confirmation, the app downloads its update, replaces itself and reopens automatically. Existing permissions, certificates and drafts are retained. An active structure edit finishes before the update continues. If an older version reports an architecture error during installation, install the 2.0.2 DMG manually.
5. If an Office access grant is missing, open setup or choose **Repair Add-in**. Adding Excel may require its first file-access and Automation grants.

Closing the window keeps the helper running in the menu bar. Reopen the app from Applications to restore a hidden icon. The menu shows the current version. Updates show download progress and can be cancelled; after installation, the app reopens automatically.

## Paste and edit

1. Open a new or existing Word document, PowerPoint presentation or Excel workbook.
2. Select a structure in ChemDraw and copy it with **⌘C**.
3. Paste in Office with **⌘V**, right-click **Paste**, or the panel's **Paste editable drawing / 粘贴可编辑绘图** button.
4. Double-click the drawing to edit it in ChemDraw. Press **⌘S** or choose **Save** to update the original Office image and continue editing. Close the ChemDraw document to return to the original Office document.
5. Save your Office document whenever you choose. New, unsaved documents support direct paste, opening, and write-back.

Pasting during an existing edit creates an independent drawing. The original edit keeps its Office document and ChemDraw target through window switches and Save As. The panel and setup window show operation progress, specific failure reasons, and the next action.

## Frequently asked questions

### How do I keep ChemDraw structures editable in Word for Mac?

Paste through this add-in, then double-click the drawing to edit its chemical source. Saving in ChemDraw updates the original Office image. The same workflow supports PowerPoint and Excel. Follow the [quick start](docs/editable-chemdraw-office-mac.md).

### Do I need to save a new Office document first?

New, unsaved Word documents, PowerPoint presentations and Excel workbooks support pasting, opening and write-back. Save your Office document when you choose.

### What about existing Windows ChemDraw OLE objects?

Version 2.0.1 opens existing Windows ChemDraw OLE objects in Mac ChemDraw and saves edits back to the original Office document. Word and PowerPoint have live application checks; Excel has file-format and transaction checks, with application testing pending. See [version details](#version-201).

### Where can I get help?

The panel and setup window show the failed step and the next action. [Report an issue](https://github.com/wan-qiyuan/chemdraw-add-in-for-mac/issues/new) with your macOS, ChemDraw, Office and add-in versions, the steps to reproduce the problem and the error text.

## Local data and recovery

Certificates, captured structures, and editing drafts remain in `~/Library/Application Support/ChemOffice/work` across upgrades. Each Office app exchanges previews through its own sandbox cache.

Closing the original Word, PowerPoint or Excel document retains the latest local draft and closes its matching ChemDraw editing window. An interrupted edit can be resumed by double-clicking the original drawing. Closed drafts are retained under `recovery` when starting another edit.

The helper captures chemical clipboard data during explicit paste operations, and editing runs locally. The optional Office panel connects to a local HTTPS service; its Office.js library loads from Microsoft's CDN.

## Build and validation

Source builds require Apple's command-line tools with Swift 5.7 or later. Run `zsh scripts/build.sh` for the current architecture or `zsh scripts/build.sh --universal` for Apple Silicon and Intel. See the [installation guide](docs/installation.md) for packaging and signing setup.

PowerPoint OLE command-line tools are available after building:

```sh
build/chemoffice ole-extract input.pptx output.cdx
build/chemoffice ole-export input.pptx edited.cdx new-copy.pptx
build/chemoffice ole-new source.cdx new-presentation.pptx
```

These extract the first ChemDraw object, export an edited presentation copy, or create a new OLE presentation. Word also provides `word-ole-new` and `word-ole-export`. Choose new output filenames. Run `zsh scripts/test-ole.sh`, `zsh scripts/test-renderer.sh`, and `zsh scripts/test-native.sh` for full OLE, windowless SDK and native regression checks, or `zsh scripts/package.sh --local-test` to build universal DMG and ZIP packages.

Completed checks are recorded in [installation readiness](docs/installation-readiness-results.md) and [unsaved Office document checks](docs/unsaved-office-results.md). Practice documents are in [examples](examples/README.md).

## Acknowledgments

- Built upon the open-source foundation of [BoeingART/chemdraw-add-in-for-mac](https://github.com/BoeingART/chemdraw-add-in-for-mac) and its contributors, whose native macOS OLE workflow made this work possible.
- Special thanks to **Gemini Neon** and **GPT 6.3 Astra** for their collaborative architecture planning, pure-Swift Dual EMF/EMF+ vector engine engineering, Mac Office clip/shadow forensic debugging, and end-to-end macOS + Windows 11 verification.

Copyright 2026 ChemDraw Add-in for Mac contributors. Released under the [Apache License, Version 2.0](LICENSE).
