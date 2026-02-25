import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services

QtObject {
    id: root

    property var pluginService: null
    property string trigger: "vs"

    signal itemsChanged

    // Settings
    property string editorMode: "VSCode - Insiders"
    property string customExecutable: ""
    property string customConfigDir: ""
    property bool showFiles: true
    property bool showFolders: true
    property bool showProjects: true
    property bool extractWorktrees: true
    property int maxResults: 50

    // Cached data
    property var cachedFiles: []
    property var cachedFolders: []
    property var cachedProjects: []
    property var expandedProjects: []  // Projects with worktrees expanded

    // Raw data from processes
    property string storageRawData: ""
    property string projectsRawData: ""

    // Worktree extraction state
    property var worktreeQueue: []
    property int worktreeIndex: 0
    property string worktreeRawData: ""
    property bool worktreeExtractionInProgress: false
    property var processedProjectIndices: ({})  // Track which projects have been processed

    // Home directory
    property string homeDir: Quickshell.env("HOME") || "/home"

    // Editor configurations
    readonly property var editorConfigs: ({
        "VSCode": { configDir: "Code", executable: "code" },
        "VSCode - Insiders": { configDir: "Code - Insiders", executable: "code-insiders" },
        "VSCodium": { configDir: "VSCodium", executable: "codium" },
        "VSCodium - Insiders": { configDir: "VSCodium - Insiders", executable: "codium-insiders" },
        "Cursor": { configDir: "Cursor", executable: "cursor" },
        "Windsurf": { configDir: "Windsurf", executable: "windsurf" },
        "Windsurf - Next": { configDir: "Windsurf - Next", executable: "windsurf-next" },
        "Antigravity": { configDir: "Antigravity", executable: "antigravity" },
        "Custom": { configDir: "", executable: "" }
    })

    // Timer to trigger initial load
    property var initTimer: Timer {
        interval: 100
        repeat: false
        running: true
        onTriggered: {
            root.refreshCache();
        }
    }

    // Process to read storage.json
    property var storageProcess: Process {
        command: ["cat", root.getStoragePath()]
        running: false

        stdout: SplitParser {
            splitMarker: ""
            onRead: function(data) {
                root.storageRawData += data;
            }
        }

        onExited: function(exitCode, exitStatus) {
            if (exitCode === 0) {
                root.parseStorageData();
            } else {
                console.warn("VSCodeLauncher: Failed to read storage.json, exit code:", exitCode);
            }
        }
    }

    // Process to read projects.json
    property var projectsProcess: Process {
        command: ["cat", root.getProjectsPath()]
        running: false

        stdout: SplitParser {
            splitMarker: ""
            onRead: function(data) {
                root.projectsRawData += data;
            }
        }

        onExited: function(exitCode, exitStatus) {
            if (exitCode === 0) {
                root.parseProjectsData();
            } else {
                console.warn("VSCodeLauncher: Failed to read projects.json, exit code:", exitCode);
            }
        }
    }

    // Process to get git worktrees for a project
    property var worktreeProcess: Process {
        command: ["git", "worktree", "list"]
        running: false

        stdout: SplitParser {
            splitMarker: ""
            onRead: function(data) {
                root.worktreeRawData += data;
            }
        }

        onExited: function(exitCode, exitStatus) {
            root.processWorktreeResult(exitCode);
        }
    }

    Component.onCompleted: {
        if (pluginService) {
            trigger = pluginService.loadPluginData("vscodeLauncher", "trigger", "vs");
            editorMode = pluginService.loadPluginData("vscodeLauncher", "editorMode", "VSCode - Insiders");
            customExecutable = pluginService.loadPluginData("vscodeLauncher", "customExecutable", "");
            customConfigDir = pluginService.loadPluginData("vscodeLauncher", "customConfigDir", "");
            showFiles = pluginService.loadPluginData("vscodeLauncher", "showFiles", true);
            showFolders = pluginService.loadPluginData("vscodeLauncher", "showFolders", true);
            showProjects = pluginService.loadPluginData("vscodeLauncher", "showProjects", true);
            extractWorktrees = pluginService.loadPluginData("vscodeLauncher", "extractWorktrees", true);
            var maxResultsStr = pluginService.loadPluginData("vscodeLauncher", "maxResults", "50");
            maxResults = parseInt(maxResultsStr, 10) || 50;
        }
    }

    function getConfigDir() {
        // For Custom mode, use the custom config dir
        if (editorMode === "Custom" && customConfigDir && customConfigDir.length > 0) {
            // If it's an absolute path, use it directly
            if (customConfigDir.indexOf("/") === 0) {
                return customConfigDir;
            }
            // Otherwise treat as relative to ~/.config/
            return homeDir + "/.config/" + customConfigDir;
        }
        var config = editorConfigs[editorMode] || editorConfigs["VSCode - Insiders"];
        return homeDir + "/.config/" + config.configDir;
    }

    function getStoragePath() {
        return getConfigDir() + "/User/globalStorage/storage.json";
    }

    function getProjectsPath() {
        return getConfigDir() + "/User/globalStorage/alefragnani.project-manager/projects.json";
    }

    function getExecutable() {
        // For Custom mode or if custom executable is set, use it
        if (customExecutable && customExecutable.length > 0) {
            return customExecutable;
        }
        if (editorMode === "Custom") {
            return "code";  // Default fallback for Custom mode
        }
        var config = editorConfigs[editorMode] || editorConfigs["VSCode - Insiders"];
        return config.executable;
    }

    function refreshCache() {
        // Clear accumulated data before reading
        storageRawData = "";
        projectsRawData = "";
        
        storageProcess.command = ["cat", getStoragePath()];
        projectsProcess.command = ["cat", getProjectsPath()];
        storageProcess.running = true;
        projectsProcess.running = true;
    }

    function parseStorageData() {
        var data = storageRawData;
        if (!data || data.length === 0) {
            cachedFiles = [];
            cachedFolders = [];
            return;
        }

        try {
            var storage = JSON.parse(data);
            if (!storage.lastKnownMenubarData || !storage.lastKnownMenubarData.menus) {
                cachedFiles = [];
                cachedFolders = [];
                return;
            }

            var menuItems = storage.lastKnownMenubarData.menus.File.items;
            var recentMenu = null;
            for (var i = 0; i < menuItems.length; i++) {
                if (menuItems[i].id === "submenuitem.MenubarRecentMenu") {
                    recentMenu = menuItems[i];
                    break;
                }
            }

            if (!recentMenu || !recentMenu.submenu) {
                cachedFiles = [];
                cachedFolders = [];
                return;
            }

            var files = [];
            var folders = [];

            for (var j = 0; j < recentMenu.submenu.items.length; j++) {
                var item = recentMenu.submenu.items[j];
                if (item.id === "openRecentFile" && item.enabled === true && item.uri && item.uri.path) {
                    files.push(item.uri.path);
                } else if (item.id === "openRecentFolder" && item.enabled === true && item.uri && item.uri.path) {
                    folders.push(item.uri.path);
                }
            }

            cachedFiles = files;
            cachedFolders = folders;
            itemsChanged();
        } catch (e) {
            console.warn("VSCodeLauncher: Error parsing storage.json:", e);
            cachedFiles = [];
            cachedFolders = [];
        }
    }

    function parseProjectsData() {
        var data = projectsRawData;
        if (!data || data.length === 0) {
            cachedProjects = [];
            expandedProjects = [];
            return;
        }

        try {
            var projects = JSON.parse(data);
            if (!Array.isArray(projects)) {
                cachedProjects = [];
                expandedProjects = [];
                return;
            }

            var result = [];
            for (var i = 0; i < projects.length; i++) {
                var project = projects[i];
                var path = project.rootPath || "";
                if (!path || path.indexOf("vscode:") === 0) continue;
                if (project.enabled === false) continue;
                result.push(project);
            }
            cachedProjects = result;

            // Start worktree extraction if enabled
            if (extractWorktrees && result.length > 0) {
                // Immediately show projects, then lazily extract worktrees
                expandedProjects = result.slice();  // Copy original projects first
                itemsChanged();  // Show immediately
                startWorktreeExtraction();
            } else {
                expandedProjects = result;
                itemsChanged();
            }
        } catch (e) {
            console.warn("VSCodeLauncher: Error parsing projects.json:", e);
            cachedProjects = [];
            expandedProjects = [];
        }
    }

    function startWorktreeExtraction() {
        worktreeQueue = cachedProjects.slice();  // Copy array
        worktreeIndex = 0;
        processedProjectIndices = {};
        worktreeExtractionInProgress = true;
        processNextWorktree();
    }

    function processNextWorktree() {
        if (worktreeIndex >= worktreeQueue.length) {
            // Done processing all projects
            worktreeExtractionInProgress = false;
            return;
        }

        var project = worktreeQueue[worktreeIndex];
        var projectPath = project.rootPath || "";

        // Check if project path exists and has .git
        worktreeRawData = "";
        worktreeProcess.command = ["git", "-C", projectPath, "worktree", "list"];
        worktreeProcess.running = true;
    }

    function processWorktreeResult(exitCode) {
        var project = worktreeQueue[worktreeIndex];
        var projectName = project.name || "";
        var projectIndex = worktreeIndex;

        if (exitCode === 0 && worktreeRawData.length > 0) {
            // Parse worktree output
            var lines = worktreeRawData.split("\n");
            var worktrees = [];

            for (var i = 0; i < lines.length; i++) {
                var line = lines[i].trim();
                if (!line) continue;

                // Format: /path/to/worktree  <commit> [branch]
                var parts = line.split(/\s+/);
                if (parts.length >= 3) {
                    var wtPath = parts[0];
                    var wtBranch = parts[2];
                    
                    // Remove brackets from branch name
                    if (wtBranch.indexOf("[") === 0) {
                        wtBranch = wtBranch.substring(1);
                    }
                    if (wtBranch.indexOf("]") === wtBranch.length - 1) {
                        wtBranch = wtBranch.substring(0, wtBranch.length - 1);
                    }

                    worktrees.push({
                        path: wtPath,
                        branch: wtBranch
                    });
                }
            }

            // If multiple worktrees found, replace project with expanded entries
            if (worktrees.length > 1) {
                var newExpanded = [];
                
                for (var k = 0; k < expandedProjects.length; k++) {
                    // Find the original project and replace it
                    if (expandedProjects[k].rootPath === project.rootPath && 
                        expandedProjects[k].name === project.name &&
                        !processedProjectIndices[k]) {
                        
                        // Replace with worktree entries
                        for (var j = 0; j < worktrees.length; j++) {
                            var wt = worktrees[j];
                            newExpanded.push({
                                name: projectName + ":" + wt.branch,
                                rootPath: wt.path,
                                tags: project.tags || [],
                                enabled: true
                            });
                        }
                        processedProjectIndices[k] = true;
                    } else {
                        newExpanded.push(expandedProjects[k]);
                    }
                }
                
                expandedProjects = newExpanded;
                itemsChanged();  // Update UI after each project's worktrees are loaded
            }
        }

        // Process next project
        worktreeIndex++;
        processNextWorktree();
    }

    function getBasename(path) {
        if (!path) return "";
        var parts = path.split("/");
        return parts[parts.length - 1] || path;
    }

    function shortenPath(path, maxLength) {
        maxLength = maxLength || 50;
        if (!path || path.length <= maxLength) return path;

        var parts = path.split("/");
        if (parts.length <= 1) return path;

        var result = "";
        for (var i = parts.length - 1; i >= 0; i--) {
            var part = parts[i];
            if (!part) continue;

            var candidate = ".../" + part + result;
            if (candidate.length <= maxLength) {
                result = "/" + part + result;
            } else {
                break;
            }
        }

        return "..." + result;
    }

    function matchesFilters(item, filters) {
        if (filters.length === 0) return true;

        var lowerItem = item.toLowerCase();
        for (var i = 0; i < filters.length; i++) {
            if (lowerItem.indexOf(filters[i]) === -1) {
                return false;
            }
        }
        return true;
    }

    function getItems(query) {
        var items = [];
        var trimmed = query ? query.trim() : "";
        var lowerQuery = trimmed.toLowerCase();

        // Parse query for special filters
        var allFilters = lowerQuery.split(/\s+/).filter(function(t) { return t.length > 0; });
        var filters = [];
        var typeFilter = null;

        // Check for type filter keywords
        var typeKeywords = ["file", "folder", "project"];
        for (var i = 0; i < allFilters.length; i++) {
            if (typeKeywords.indexOf(allFilters[i]) !== -1 && !typeFilter) {
                typeFilter = allFilters[i];
            } else {
                filters.push(allFilters[i]);
            }
        }

        var count = 0;

        // Add "New Window" item always on top.
        // _preScored bypasses DMS Scorer text matching in trigger mode,
        // ensuring this item survives even when query doesn't match the name.
        // In "All" mode (phase 2), DMS overwrites _preScored to 900-j anyway.
        items.push({
            name: "New Empty Window",
            comment: "Open new empty " + editorMode + " window",
            action: "newwindow",
            icon: "material:add_box",
            categories: ["VSCode Launcher"],
            _preScored: 10000
        });
        count++;

        // Show projects if enabled (use expandedProjects which includes worktrees)
        var projectsToShow = extractWorktrees ? expandedProjects : cachedProjects;
        if (showProjects && count < maxResults) {
            for (var pi = 0; pi < projectsToShow.length && count < maxResults; pi++) {
                var project = projectsToShow[pi];
                var pname = project.name || "";
                var ppath = project.rootPath || "";

                if (typeFilter && typeFilter !== "project") continue;

                if (matchesFilters(pname, filters) || matchesFilters(ppath, filters)) {
                    items.push({
                        name: pname,
                        comment: shortenPath(ppath),
                        action: "folder:" + ppath,
                        icon: "material:folder",
                        categories: ["VSCode Launcher"]
                    });
                    count++;
                }
            }
        }

        // Show files if enabled
        if (showFiles && count < maxResults) {
            for (var fi = 0; fi < cachedFiles.length && count < maxResults; fi++) {
                var fpath = cachedFiles[fi];
                if (!fpath) continue;

                if (typeFilter && typeFilter !== "file") continue;

                if (matchesFilters(fpath, filters)) {
                    items.push({
                        name: "File: " + getBasename(fpath),
                        comment: shortenPath(fpath),
                        action: "file:" + fpath,
                        icon: "material:description",
                        categories: ["VSCode Launcher"]
                    });
                    count++;
                }
            }
        }

        // Show folders if enabled
        if (showFolders && count < maxResults) {
            for (var di = 0; di < cachedFolders.length && count < maxResults; di++) {
                var dpath = cachedFolders[di];
                if (!dpath) continue;

                if (typeFilter && typeFilter !== "folder") continue;

                if (matchesFilters(dpath, filters)) {
                    items.push({
                        name: "Folder: " + getBasename(dpath),
                        comment: shortenPath(dpath),
                        action: "folder:" + dpath,
                        icon: "material:folder_open",
                        categories: ["VSCode Launcher"]
                    });
                    count++;
                }
            }
        }

        return items;
    }

    function executeItem(item) {
        if (!item || !item.action) return;

        var colonIndex = item.action.indexOf(":");
        var actionType = colonIndex > 0 ? item.action.substring(0, colonIndex) : item.action;
        var actionData = colonIndex > 0 ? item.action.substring(colonIndex + 1) : "";
        var exe = getExecutable();

        if (actionType === "newwindow") {
            Quickshell.execDetached([exe, "-n"]);
            if (ToastService) ToastService.showInfo("Opening new " + editorMode + " window");
        } else if (actionType === "file") {
            var fileUri = actionData.indexOf("file://") === 0 ? actionData : "file://" + actionData;
            Quickshell.execDetached([exe, "--file-uri", fileUri]);
            if (ToastService) ToastService.showInfo("Opening " + getBasename(actionData));
        } else if (actionType === "folder") {
            var folderUri = actionData.indexOf("file://") === 0 ? actionData : "file://" + actionData;
            Quickshell.execDetached([exe, "--folder-uri", folderUri]);
            if (ToastService) ToastService.showInfo("Opening " + getBasename(actionData));
        }
    }

    onTriggerChanged: {
        if (!pluginService) return;
        pluginService.savePluginData("vscodeLauncher", "trigger", trigger);
        itemsChanged();
    }

    onEditorModeChanged: {
        if (!pluginService) return;
        pluginService.savePluginData("vscodeLauncher", "editorMode", editorMode);
        refreshCache();
    }
}
