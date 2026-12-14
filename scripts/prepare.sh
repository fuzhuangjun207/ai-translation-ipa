#!/bin/bash
set -e
echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
brew install xcodegen >/dev/null 2>&1 || brew install xcodegen
cd probe && xcodegen generate && cd ..
mkdir -p ios/App/App.xcworkspace
cat > ios/App/App.xcworkspace/contents.xcworkspacedata <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<Workspace version = "1.0"><FileRef location = "group:../../probe/LiveCaptionProbe.xcodeproj"></FileRef></Workspace>
EOF
ls probe/LiveCaptionProbe.xcodeproj/xcshareddata/xcschemes/
