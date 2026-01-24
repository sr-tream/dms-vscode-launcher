.pragma library

// Helper functions for VSCode Launcher
// These run synchronously to read JSON config files

function readJsonFile(path) {
    try {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "file://" + path, false); // Synchronous
        xhr.send(null);
        if (xhr.status === 200 || xhr.status === 0) {
            return JSON.parse(xhr.responseText);
        }
    } catch (e) {
        console.warn("VSCodeLauncher: Failed to read " + path + ": " + e);
    }
    return null;
}

function getRecentItems(storagePath) {
    var storage = readJsonFile(storagePath);
    if (!storage) return { files: [], folders: [] };

    try {
        if (!storage.lastKnownMenubarData || !storage.lastKnownMenubarData.menus) {
            return { files: [], folders: [] };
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
            return { files: [], folders: [] };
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

        return { files: files, folders: folders };
    } catch (e) {
        console.warn("VSCodeLauncher: Error parsing storage.json: " + e);
        return { files: [], folders: [] };
    }
}

function getProjects(projectsPath) {
    var projects = readJsonFile(projectsPath);
    if (!projects || !Array.isArray(projects)) return [];

    var result = [];
    for (var i = 0; i < projects.length; i++) {
        var project = projects[i];
        var path = project.rootPath || "";
        if (!path || path.indexOf("vscode:") === 0) continue;
        if (project.enabled === false) continue;
        result.push(project);
    }
    return result;
}
