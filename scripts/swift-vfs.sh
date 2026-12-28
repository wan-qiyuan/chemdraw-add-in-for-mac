#!/bin/zsh
# Generates an LLVM VFS overlay masking stale duplicate module.modulemap in CLT if present.
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
mkdir -p "$PROJECT_DIR/build"
print -r -- "-module-cache-path $PROJECT_DIR/build/ModuleCache"
if [[ -f /Library/Developer/CommandLineTools/usr/include/swift/module.modulemap && -f /Library/Developer/CommandLineTools/usr/include/swift/bridging.modulemap ]]; then
    : > "$PROJECT_DIR/build/empty.modulemap"
    cat > "$PROJECT_DIR/build/swift-vfs.yaml" <<EOF
{
  "version": 0,
  "roots": [
    {
      "name": "/Library/Developer/CommandLineTools/usr/include/swift",
      "type": "directory",
      "contents": [
        { "name": "module.modulemap", "type": "file", "external-contents": "$PROJECT_DIR/build/empty.modulemap" }
      ]
    }
  ]
}
EOF
    print -r -- "-Xfrontend -vfsoverlay -Xfrontend $PROJECT_DIR/build/swift-vfs.yaml -Xcc -ivfsoverlay -Xcc $PROJECT_DIR/build/swift-vfs.yaml"
fi
