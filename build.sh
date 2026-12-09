#!/bin/zsh
# Builds Slowdive.app from main.swift.
#
#   1. Install Apple's command line tools once:   xcode-select --install
#   2. In Terminal, cd into this folder and run:  zsh build.sh
#
#   zsh build.sh                       asks where to install (Enter = this folder)
#   zsh build.sh ~/Slowdive            installs there, no questions
#   zsh build.sh --clean ~/Slowdive    ...and deletes the downloaded files afterwards
#
# Folder layout (this script sits in the root of the download):
#   build.sh  main.swift  Info.plist  Assets.car  ico.icns(optional)
#   image/wallpaper.png   image/folder/<color>.png (12 folder icons)
#   music/enter.wav       music/select.wav         music/mainmenu.flac (optional)
#
# The wallpaper, sounds and folder icons are copied INTO Slowdive.app, so the app never
# depends on the downloaded files. A "Source" folder (settings, saves, games) is created next
# to the app. Keep the app and Source together; move the whole folder if you like.
# An old Slowdive.app in that folder is replaced. "Source" is never deleted or overwritten,
# so your settings and saves survive a rebuild. Pick a folder of its own (not /Applications).

set -e
cd "$(dirname "$0")"
HERE="$(pwd)"
APP_NAME="Slowdive"
BUNDLE="${APP_NAME}.app"

# The files that came with the download. --clean deletes only these, nothing else.
PACKAGE_FILES=(main.swift build.sh Info.plist ico.icns Assets.car make-dmg.sh make-icon.sh
               README.md LICENSE .DS_Store)
PACKAGE_DIRS=(image music AppIcon.icon)

main() {
    local CLEAN=no DEST="" arg f d ANSWER

    for arg in "$@"; do
        case "$arg" in
            --clean) CLEAN=yes ;;
            *) DEST="$arg" ;;
        esac
    done

    # --- 0. Where to install ------------------------------------------------
    if [ -z "$DEST" ] && [ -t 0 ]; then
        echo "Where should $APP_NAME be installed?"
        echo "Type a folder, or drag one into this window. Press Enter to use this folder."
        printf "> "
        read -r DEST || DEST=""
    fi
    if [ -z "$DEST" ]; then DEST="$HERE"; fi

    DEST="${DEST//\\/}"            # drop the backslashes Terminal adds when you drag a folder in
    DEST="${DEST/#\~/$HOME}"       # ~ means your home folder
    DEST="${DEST%/}"
    case "$DEST" in
        /*) ;;
        *) echo "Please give a full folder path that starts with / or ~  (got: '$DEST')"; return 1 ;;
    esac
    mkdir -p "$DEST" || { echo "Could not create $DEST"; return 1; }
    DEST="$(cd "$DEST" && pwd)"

    SOURCE_DIR="$DEST/Source"
    DATA_DIR="$SOURCE_DIR/$APP_NAME"             # settings (launcher-config.json)
    ASSETS_DIR="$DATA_DIR/${APP_NAME}-src"       # only holds the compiled copy of main.swift for a moment

    # --- 1. Swift compiler check --------------------------------------------
    if ! command -v swiftc >/dev/null 2>&1; then
        echo "The Swift compiler was not found."
        echo "Installing Apple's command line tools (a window will pop up)..."
        xcode-select --install || true
        echo "When the install has finished, run this script again."
        return 1
    fi

    # --- 2. Folders the launcher expects ------------------------------------
    mkdir -p "$SOURCE_DIR/Switch/Games" "$SOURCE_DIR/Switch/Save" "$ASSETS_DIR"

    # --- 3. Empty game list (only if you don't have a config yet) -----------
    local CONFIG="$DATA_DIR/launcher-config.json"
    if [ ! -f "$CONFIG" ]; then
        echo "Creating empty game list..."
        cat > "$CONFIG" <<'EOF'
{
  "settings": {},
  "tiles": []
}
EOF
    fi

    # --- 4. Build -----------------------------------------------------------
    # main.swift finds its Source folder by the layout Source/<name>/<name>-src/main.swift, so we
    # compile a copy that sits there (renaming the internal folder names to match this app).
    # (The folder names are all it needs, so the copy is deleted again right after compiling.)
    sed "s/Gamecube/${APP_NAME}/g" "$HERE/main.swift" > "$ASSETS_DIR/main.swift"

    rm -rf "$DEST/$BUNDLE"
    mkdir -p "$DEST/$BUNDLE/Contents/MacOS" "$DEST/$BUNDLE/Contents/Resources"

    echo "Compiling (this takes about a minute)..."
    swiftc -O -parse-as-library "$ASSETS_DIR/main.swift" \
        -target "$(uname -m)-apple-macos13.0" \
        -framework GameController -framework AVFoundation -framework AVKit \
        -o "$DEST/$BUNDLE/Contents/MacOS/$APP_NAME"
    rm -f "$ASSETS_DIR/main.swift"
    rmdir "$ASSETS_DIR" 2>/dev/null || true      # only removed when empty, so your own files stay

    cp "$HERE/Info.plist" "$DEST/$BUNDLE/Contents/Info.plist"

    # --- 5. Put the wallpaper, sounds and folder icons inside the app ----------
    for d in image music; do
        if [ -d "$HERE/$d" ]; then
            cp -R "$HERE/$d" "$DEST/$BUNDLE/Contents/Resources/"
        else
            echo "Note: no '$d' folder next to build.sh, so that part will be missing from the app."
        fi
    done
    find "$DEST/$BUNDLE/Contents/Resources" -name .DS_Store -delete 2>/dev/null || true

    # --- 6. Icon ------------------------------------------------------------
    if [ -f "$HERE/ico.icns" ]; then
        cp "$HERE/ico.icns" "$DEST/$BUNDLE/Contents/Resources/AppIcon.icns"
    fi
    # Optional: precompiled Tahoe icon styles (Default / Dark / Clear / Tinted)
    if [ -f "$HERE/Assets.car" ]; then
        cp "$HERE/Assets.car" "$DEST/$BUNDLE/Contents/Resources/Assets.car"
        /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$DEST/$BUNDLE/Contents/Info.plist" 2>/dev/null \
            || /usr/libexec/PlistBuddy -c "Set :CFBundleIconName AppIcon" "$DEST/$BUNDLE/Contents/Info.plist"
    fi

    # --- 7. Sign (free, ad-hoc) ---------------------------------------------
    codesign --force --deep --sign - "$DEST/$BUNDLE" 2>/dev/null || true
    xattr -cr "$DEST/$BUNDLE" 2>/dev/null || true
    touch "$DEST/$BUNDLE"

    echo
    echo "Installed: $DEST/$BUNDLE"

    # --- 8. Optionally delete the downloaded files --------------------------
    if [ "$CLEAN" = no ] && [ -t 0 ]; then
        echo
        printf "Delete the downloaded files in %s now? The app and Source folder are kept. [y/N] " "$HERE"
        read -r ANSWER || ANSWER=""
        case "$ANSWER" in y|Y|yes|YES) CLEAN=yes ;; esac
    fi
    if [ "$CLEAN" = yes ]; then
        echo "Cleaning up..."
        for f in "${PACKAGE_FILES[@]}"; do rm -f "$HERE/$f"; done
        for d in "${PACKAGE_DIRS[@]}"; do rm -rf "$HERE/$d"; done
        cd "$HOME"
        rmdir "$HERE" 2>/dev/null || true      # only removes the folder if it is now empty
    fi

    echo "Double-click Slowdive to start. Press Cmd+, inside it to add your games."
}

main "$@"
exit $?
