#!/bin/zsh
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
CFM_BRANDING="$PROJECT_DIR/build/branding"
mkdir -p "$CFM_BRANDING/app.iconset"
CFM_RENDERER="$CFM_BRANDING/render-icon"
if [[ ! -x "$CFM_RENDERER" || "$PROJECT_DIR/scripts/branding.sh" -nt "$CFM_RENDERER" ]]; then
    cat > "$CFM_RENDERER.swift" <<'SWIFT'
import AppKit

let args = CommandLine.arguments
let svg = try String(contentsOfFile:args[1], encoding:.utf8)
guard let pixels = Int(args[2]),
      let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:pixels, pixelsHigh:pixels,
          bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
          colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0),
      let context = NSGraphicsContext(bitmapImageRep:bitmap) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
func draw(_ source:String) {
    guard let image = NSImage(data:Data(source.utf8)) else { exit(1) }
    image.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels), from:.zero, operation:.sourceOver, fraction:1)
}
// AppKit drops paths using the SVG composite filter. Draw the background
// separately and reproduce the artwork's shadow with Core Graphics.
let filter = "filter:url(#filter26)"
if svg.contains(filter) {
    let plain = svg.replacingOccurrences(of:filter,with:"")
    draw(plain.replacingOccurrences(of:"<path[^>]*>",with:"",options:.regularExpression))
    context.cgContext.setShadow(offset:.zero,blur:CGFloat(pixels)*4/80,
                                color:CGColor(gray:72.0/255,alpha:1))
    draw(plain.replacingOccurrences(of:"<rect[^>]*>",with:"",options:.regularExpression))
} else {
    draw(svg)
}
NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using:.png, properties:[:]) else { exit(1) }
try png.write(to:URL(fileURLWithPath:args[3]), options:.atomic)
SWIFT
    VFS=($(zsh "$PROJECT_DIR/scripts/swift-vfs.sh"))
    xcrun swiftc "${VFS[@]}" "$CFM_RENDERER.swift" -o "$CFM_RENDERER"
fi
cfm_render() {
    if [[ ! "$3" -nt "$1" || ! "$3" -nt "$CFM_RENDERER" ]]; then
        "$CFM_RENDERER" "$1" "$2" "$3"
    fi
}
for CFM_SIZE in 16 32 80; do
    cfm_render "$PROJECT_DIR/office/addin/icon.svg" "$CFM_SIZE" "$PROJECT_DIR/office/addin/icon-$CFM_SIZE.png"
done
for CFM_SIZE in 16 32 128 256 512; do
    cfm_render "$PROJECT_DIR/office/addin/icon.svg" "$CFM_SIZE" "$CFM_BRANDING/app.iconset/icon_${CFM_SIZE}x${CFM_SIZE}.png"
    CFM_DOUBLE=$((CFM_SIZE * 2))
    cfm_render "$PROJECT_DIR/office/addin/icon.svg" "$CFM_DOUBLE" "$CFM_BRANDING/app.iconset/icon_${CFM_SIZE}x${CFM_SIZE}@2x.png"
done
if ! /usr/bin/iconutil -c icns "$CFM_BRANDING/app.iconset" -o "$CFM_BRANDING/app.icns" 2>"$CFM_BRANDING/iconutil.log"; then
    # Some sandboxed builds cannot access iconutil's conversion service.
    # Modern ICNS chunks store the iconset PNGs verbatim.
    python3 - "$CFM_BRANDING" <<'PYTHON'
import pathlib, struct, sys
root = pathlib.Path(sys.argv[1])
def chunk(tag, data):
    return struct.pack(">4sI", tag, len(data)+8) + data
parts = []
for size, tags in [(16,(b'icp4',b'ic11')), (32,(b'icp5',b'ic12')), (128,(b'ic07',b'ic13')),
                   (256,(b'ic08',b'ic14')), (512,(b'ic09',b'ic10'))]:
    for suffix, tag in zip(('', '@2x'), tags):
        data = (root/'app.iconset'/f'icon_{size}x{size}{suffix}.png').read_bytes()
        pixels = size * (2 if suffix else 1)
        if data[:8] != b'\x89PNG\r\n\x1a\n' or struct.unpack('>II',data[16:24]) != (pixels,pixels):
            raise ValueError('Invalid icon bitmap')
        parts.append(chunk(tag,data))
(root/'app.icns').write_bytes(chunk(b'icns',b''.join(parts)))
PYTHON
fi
cfm_render "$PROJECT_DIR/assets/menu-bar-icon.svg" 72 "$CFM_BRANDING/menu-bar-icon.png"
print 'Generated application, Office, banner and menu-bar images from the current SVG artwork.'
