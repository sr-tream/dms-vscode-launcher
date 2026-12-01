import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins
import qs.DCommon.Widgets

PluginSettings {
    id: root
    pluginId: "vscodeLauncher"

    StyledText {
        width: parent.width
        text: "VSCode Launcher"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: "Quick access to recent Visual Studio Code files, folders, and projects directly from the launcher."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    DDropdown {
        id: editorDropdown
        text: "Editor"
        description: "Select your preferred code editor"
        currentValue: root.loadValue("editorMode", "VSCode - Insiders")
        options: [
            "VSCode",
            "VSCode - Insiders",
            "VSCodium",
            "VSCodium - Insiders",
            "Cursor",
            "Windsurf",
            "Windsurf - Next",
            "Antigravity",
            "Custom"
        ]
        dropdownWidth: 180
        onValueChanged: function(value) {
            root.saveValue("editorMode", value);
        }
    }

    StringSetting {
        id: customConfigDirSetting
        visible: editorDropdown.currentValue === "Custom"
        settingKey: "customConfigDir"
        label: "Config Directory"
        description: "Path to config dir (e.g., 'Code' for ~/.config/Code/ or absolute path)"
        placeholder: "Code"
        defaultValue: ""
    }

    StringSetting {
        id: customExeSetting
        visible: editorDropdown.currentValue === "Custom"
        settingKey: "customExecutable"
        label: "Executable"
        description: "Command or path to the editor executable"
        placeholder: "code"
        defaultValue: ""
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    StyledText {
        width: parent.width
        text: "Trigger"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    ToggleSetting {
        id: noTriggerToggle
        settingKey: "noTrigger"
        label: "Always Active"
        description: value ? "Items will always show in the launcher (no trigger needed)." : "Set the trigger text to activate this plugin."
        defaultValue: false
        onValueChanged: {
            if (value) {
                root.saveValue("trigger", "");
            } else {
                root.saveValue("trigger", triggerSetting.value || "vs");
            }
        }
    }

    StringSetting {
        id: triggerSetting
        visible: !noTriggerToggle.value
        settingKey: "trigger"
        label: "Trigger"
        description: "Examples: vs, code, vsc, etc."
        placeholder: "vs"
        defaultValue: "vs"
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    StyledText {
        width: parent.width
        text: "Content Filters"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    ToggleSetting {
        id: showFilesSetting
        settingKey: "showFiles"
        label: "Show Recent Files"
        description: "Include recent files from the editor's File > Open Recent menu."
        defaultValue: true
    }

    ToggleSetting {
        id: showFoldersSetting
        settingKey: "showFolders"
        label: "Show Recent Folders"
        description: "Include recent folders from the editor's File > Open Recent menu."
        defaultValue: true
    }

    ToggleSetting {
        id: showProjectsSetting
        settingKey: "showProjects"
        label: "Show Project Manager Projects"
        description: "Include projects from the Project Manager extension."
        defaultValue: true
    }

    ToggleSetting {
        id: extractWorktreesSetting
        visible: showProjectsSetting.value
        settingKey: "extractWorktrees"
        label: "Extract Git Worktrees"
        description: "Show each git worktree as a separate entry (e.g., project:branch)."
        defaultValue: true
    }

    StringSetting {
        id: maxResultsSetting
        settingKey: "maxResults"
        label: "Max Results"
        description: "Maximum number of items to display (10-200)."
        placeholder: "50"
        defaultValue: "50"
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    StyledText {
        width: parent.width
        text: "Usage"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    Column {
        width: parent.width
        spacing: Theme.spacingXS
        leftPadding: Theme.spacingM
        bottomPadding: Theme.spacingL

        Repeater {
            model: [
                "1. Open Launcher (Ctrl+Space)",
                noTriggerToggle.value ? "2. VSCode items are always visible" : "2. Type 'vs' to filter to VSCode items",
                "3. Search by typing to filter by name/path",
                "4. Use 'file', 'folder', or 'project' to filter by type",
                "5. Press Enter to open in editor"
            ]

            StyledText {
                required property string modelData
                text: modelData
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }
        }
    }
}
