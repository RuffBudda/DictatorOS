pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.Commons as Commons
import "/usr/share/omarchy/shell/plugins/menu/MenuModel.js" as MenuModel

Item {
  id: root

  required property string omarchyPath
  required property string home
  required property bool opened

  // The parts of the Omarchy menu that count as system settings. Trigger, Install,
  // Remove and Learn stay in the menu itself (SUPER+ALT+SPACE).
  readonly property var settingsSections: ["appearance", "setup", "system", "update"]

  property var defaults: []
  property var extensions: ({})
  readonly property var catalog: Commons.I18n.parseCatalog(catalogFile.text())
  readonly property var menu: {
    const base = MenuModel.applyTranslations(defaults, catalog).filter(entry => root.validId(entry.id))
    return MenuModel.mergeMenuSources(base, root.extensionRows(base, extensions), catalog.root?.label)
  }
  readonly property var altIds: MenuModel.altVariantIds(menu.items, menu.itemOrder)
  property var guards: ({ when: {}, disabled: {} })
  readonly property var guardJobs: {
    if (!opened) return []
    const entries = {}
    for (const id of menu.itemOrder) {
      const entry = menu.items[id]
      entries[id] = { when: entry.when, disabled: entry.disabled }
    }
    const script = MenuModel.guardScript(entries)
    return script ? [["timeout", "--kill-after=0.3s", "5s", "bash", "-lc", script]] : []
  }

  function validId(id: string): bool {
    // Omarchy's route lookup lowercases ids and turns underscores into dashes.
    // The shipped guard builder also writes ids into a shell script.
    return /^[a-z0-9][a-z0-9.-]*$/.test(id) && !Object.prototype.hasOwnProperty.call(Object.prototype, id)
  }

  function extensionRows(base: var, patches: var): var {
    const originals = Object.create(null)
    for (const entry of base) originals[entry.id] = entry
    const rows = []
    for (const id of Object.keys(patches)) {
      const patch = patches[id]
      if (!root.validId(id) || !patch || typeof patch !== "object" || Array.isArray(patch)) continue
      // Merge the explicit fields before normalizing. A label-only override
      // should keep the shipped action, and a when-only override should hide it.
      rows.push(MenuModel.normalizeItem(id, Object.assign({}, originals[id], patch)))
    }
    return rows
  }

  function loadExtensions(raw: string): void {
    const content = MenuModel.stripJsonc(raw).trim()
    if (!content) {
      root.extensions = ({})
      return
    }
    try {
      const parsed = JSON.parse(content)
      const items = parsed?.items || parsed
      if (items && typeof items === "object" && !Array.isArray(items)) root.extensions = items
    } catch (error) {
      // Keep the last complete catalog while an editor is writing changes.
    }
  }

  function entryVisible(entry: var, depth: int): bool {
    if (!entry || depth >= 32) return false
    if (entry.when && root.guards.when[entry.id] !== true) return false
    if (entry.disabled && root.guards.disabled[entry.id] !== false) return false
    if (!MenuModel.isVisible(root.menu.items, root.menu.itemOrder, root.guards.when, entry)) return false
    return !entry.parent || root.entryVisible(root.menu.items[entry.parent], depth + 1)
  }

  function matches(query: string): var {
    const rows = []
    for (const id of root.menu.itemOrder) {
      if (id === "root" || root.altIds[id] || !root.settingsSections.includes(id.split(".")[0])) continue
      const entry = root.menu.items[id]
      if (!MenuModel.matchesQuery(entry, query, root.entryVisible(entry, 0))) continue
      rows.push({
        id: "command:" + id, kind: "command", name: entry.label,
        detail: MenuModel.parentPathFor(root.menu.items, id),
        route: id, action: entry.action, glyph: entry.icon, glyphFont: entry.iconFont, matched: true
      })
    }
    return rows
  }

  FileView {
    path: root.omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.defaults = MenuModel.keepMenuRows(root.defaults, text(), true)
  }

  FileView {
    path: root.home + "/.config/omarchy/extensions/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.loadExtensions(text())
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound) root.extensions = ({})
    }
  }

  FileView {
    id: catalogFile
    path: root.omarchyPath + "/default/i18n/" + Commons.I18n.language + "/menu.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  onGuardJobsChanged: guards = ({ when: {}, disabled: {} })

  Instantiator {
    model: root.guardJobs

    delegate: Process {
      required property var modelData
      command: modelData
      running: true
      stdout: StdioCollector { id: results }
      stderr: StdioCollector {}

      onExited: function(code, status) {
        if (!root.opened || code !== 0 || status !== 0) return
        const when = {}
        const disabled = {}
        for (const line of results.text.split("\n")) {
          const record = /^([a-z0-9.-]+):([wd]):([01])$/.exec(line)
          if (!record || !root.validId(record[1])) continue
          const target = record[2] === "w" ? when : disabled
          target[record[1]] = record[3] === "1"
        }
        root.guards = { when, disabled }
      }
    }
  }
}
