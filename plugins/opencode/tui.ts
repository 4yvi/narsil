// Tells Narsil what OpenCode is doing in its tab. Does nothing outside Narsil: only its terminals set NARSIL_STATUS.
// A plugin of the terminal UI: the server is shared by all tabs and does not know which one it works for.
import { Plugin } from "@opencode/plugin/tui"
import { renameSync, writeFileSync } from "node:fs"

export default Plugin.define({
  id: "narsil.status",
  setup(context) {
    const status = process.env.NARSIL_STATUS
    if (!status) return
    const file = status.replace(/\.json$/, ".opencode.json")

    // Written aside and renamed, so that the app never reads half a report.
    const report = (name: string, sessionID?: string, tool?: string) => {
      try {
        const data = { hook_event_name: name, session_id: sessionID, tool_name: tool, at: Date.now() }
        writeFileSync(`${file}.new`, JSON.stringify(data))
        renameSync(`${file}.new`, file)
      } catch {
        // Narsil is gone or its folder is: OpenCode carries on.
      }
    }

    // The server reports every session; only the one on this screen, with its subagents, is this tab's.
    const root = (sessionID: string) => context.data.session.root(sessionID)
    const mine = (sessionID: string) => {
      const route = context.ui.router.current()
      return route.type === "session" && root(route.sessionID) === root(sessionID)
    }
    const on = (type: any, name: string, tool?: string, onlyRoot = false) =>
      context.data.on(type, (event: any) => {
        const sessionID: string | undefined = event.data.sessionID ?? event.data.form?.sessionID
        if (!sessionID || !mine(sessionID) || (onlyRoot && sessionID !== root(sessionID))) return
        report(name, root(sessionID), tool)
      })

    report("SessionStart")
    const stops = [
      on("session.execution.started", "UserPromptSubmit"),
      // A subagent that finishes leaves the session working.
      on("session.execution.succeeded", "Stop", undefined, true),
      on("session.execution.failed", "Stop", undefined, true),
      on("session.execution.interrupted", "Stop", undefined, true),
      on("permission.asked", "PermissionRequest"),
      on("permission.replied", "PostToolUse"),
      on("form.created", "PreToolUse", "AskUserQuestion"),
      on("form.replied", "PostToolUse"),
      on("form.cancelled", "PostToolUse"),
    ]
    return () => stops.forEach((stop) => stop())
  },
})
