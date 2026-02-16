#!/bin/bash

# Node Memory Leak Detector - Project Setup Script
# This script generates the Xcode project using XcodeGen

set -e

echo "🚀 Node Memory Leak Detector - Project Setup"
echo "============================================="
echo ""

# Check for XcodeGen
if ! command -v xcodegen &> /dev/null; then
    echo "📦 XcodeGen not found. Installing via Homebrew..."
    
    if ! command -v brew &> /dev/null; then
        echo "❌ Homebrew not found. Please install Homebrew first:"
        echo "   /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
        exit 1
    fi
    
    brew install xcodegen
    echo "✅ XcodeGen installed successfully"
else
    echo "✅ XcodeGen found"
fi

# Navigate to project directory
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$SCRIPT_DIR"

echo ""
echo "📁 Working directory: $SCRIPT_DIR"
echo ""

# Check for project.yml
if [ ! -f "project.yml" ]; then
    echo "❌ project.yml not found. Make sure you're in the correct directory."
    exit 1
fi

echo "🔨 Generating Xcode project..."
xcodegen generate

echo ""
echo "✅ Xcode project generated successfully!"
echo ""
echo "📋 Next steps:"
echo "   1. Open NodeMemLeakDetector.xcodeproj"
echo "   2. Select the NodeMemLeakDetector scheme"
echo "   3. Configure signing (Xcode → Preferences → Accounts)"
echo "   4. Build and run (⌘R)"
echo ""
echo "⚠️  Important: Configure App Groups in Xcode:"
echo "   1. Select NodeMemLeakDetector target → Signing & Capabilities"
echo "   2. Click + Capability → App Groups"
echo "   3. Add: group.com.nodemem.leakdetector"
echo "   4. Repeat for NodeMemWidgetExtension target"
echo ""
echo "🎉 Happy monitoring!"
