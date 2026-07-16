#!/usr/bin/env python3
"""
portscope.py — Interactive terminal UI for listing and querying used ports.

Works on macOS and Linux (uses `lsof -i -P -n`).

Usage:
    python3 portscope.py

Keys:
    /        focus the search box (filter by port, PID, process name, protocol, state)
    r        refresh the port list
    k        kill the process owning the selected row (asks for confirmation)
    q        quit
"""

import subprocess
import shutil
import sys
from dataclasses import dataclass

from textual.app import App, ComposeResult
from textual.containers import Vertical
from textual.widgets import Header, Footer, Input, DataTable, Static
from textual.screen import ModalScreen
from textual.binding import Binding


@dataclass
class PortEntry:
    command: str
    pid: str
    user: str
    protocol: str  # TCP / UDP
    local_address: str
    local_port: str
    remote: str
    state: str


def parse_lsof(raw: str) -> list[PortEntry]:
    """Parse `lsof -i -P -n` output into PortEntry rows."""
    entries: list[PortEntry] = []
    lines = raw.splitlines()
    if not lines:
        return entries

    for line in lines[1:]:  # skip header row
        parts = line.split(None, 8)
        if len(parts) < 9:
            continue
        command, pid, user, _fd, _type, _device, _size, node, name = parts[:9]
        protocol = "TCP" if "TCP" in node else ("UDP" if "UDP" in node else node)

        state = ""
        if "(" in name and name.endswith(")"):
            name, state = name.rsplit("(", 1)
            name = name.strip()
            state = state.rstrip(")")

        if "->" in name:
            local_address, remote = name.split("->", 1)
            remote = remote.strip()
        else:
            local_address, remote = name, ""

        if ":" in local_address:
            addr, _, port = local_address.rpartition(":")
        else:
            addr, port = local_address, ""

        entries.append(
            PortEntry(
                command=command,
                pid=pid,
                user=user,
                protocol=protocol,
                local_address=addr or "*",
                local_port=port,
                remote=remote,
                state=state or "-",
            )
        )
    return entries


def fetch_ports() -> tuple[list[PortEntry], str | None]:
    """Run lsof and return (entries, error_message)."""
    if shutil.which("lsof") is None:
        return [], "lsof not found. Install it (e.g. `brew install lsof` or `apt install lsof`)."

    try:
        proc = subprocess.run(
            ["lsof", "-i", "-P", "-n"],
            capture_output=True,
            text=True,
            timeout=10,
        )
    except Exception as exc:  # noqa: BLE001
        return [], f"Failed to run lsof: {exc}"

    output = proc.stdout
    if not output and proc.returncode not in (0, 1):
        return [], (proc.stderr.strip() or "lsof returned no output. Try running with sudo.")

    return parse_lsof(output), None


class ConfirmKill(ModalScreen[bool]):
    """Simple yes/no confirmation modal."""

    DEFAULT_CSS = """
    ConfirmKill {
        align: center middle;
    }
    #dialog {
        width: 60;
        height: auto;
        border: thick $error;
        background: $surface;
        padding: 1 2;
    }
    #question {
        margin-bottom: 1;
    }
    """

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        with Vertical(id="dialog"):
            yield Static(self.message, id="question")
            yield Static("[y] Yes, kill it     [n / esc] Cancel")

    def on_key(self, event) -> None:
        if event.key == "y":
            self.dismiss(True)
        elif event.key in ("n", "escape"):
            self.dismiss(False)


class PortScopeApp(App):
    """Interactive port viewer / query tool."""

    TITLE = "portscope — active ports"

    CSS = """
    #search {
        dock: top;
        margin: 1 1 0 1;
    }
    #status {
        dock: bottom;
        height: 1;
        padding: 0 1;
        color: $text-muted;
    }
    DataTable {
        margin: 1;
    }
    """

    BINDINGS = [
        Binding("slash", "focus_search", "Search", show=True, key_display="/"),
        Binding("r", "refresh", "Refresh"),
        Binding("k", "kill_selected", "Kill process"),
        Binding("q", "quit", "Quit"),
    ]

    def __init__(self) -> None:
        super().__init__()
        self.all_entries: list[PortEntry] = []

    def compose(self) -> ComposeResult:
        yield Header(show_clock=True)
        yield Input(placeholder="Filter: port, PID, process name, TCP/UDP, LISTEN...", id="search")
        yield DataTable(id="table", zebra_stripes=True, cursor_type="row")
        yield Static("", id="status")
        yield Footer()

    def on_mount(self) -> None:
        table = self.query_one(DataTable)
        table.add_columns("PROCESS", "PID", "USER", "PROTO", "LOCAL ADDR", "PORT", "REMOTE", "STATE")
        self.refresh_data()

    def refresh_data(self) -> None:
        entries, error = fetch_ports()
        self.all_entries = entries
        status = self.query_one("#status", Static)
        if error:
            status.update(f"⚠ {error}")
        else:
            status.update(
                f"{len(entries)} port entries — sudo may reveal more. "
                f"Press 'r' to refresh, 'k' to kill selected, '/' to search."
            )
        self.apply_filter(self.query_one("#search", Input).value)

    def apply_filter(self, query: str) -> None:
        table = self.query_one(DataTable)
        table.clear()
        q = query.strip().lower()

        seen: set[tuple] = set()
        row_index = 0
        for e in self.all_entries:
            dedup_key = (e.command, e.pid, e.protocol, e.local_address, e.local_port, e.remote, e.state)
            if dedup_key in seen:
                continue
            seen.add(dedup_key)
            haystack = " ".join(
                [e.command, e.pid, e.user, e.protocol, e.local_address, e.local_port, e.remote, e.state]
            ).lower()
            if q and q not in haystack:
                continue
            table.add_row(
                e.command, e.pid, e.user, e.protocol, e.local_address,
                e.local_port, e.remote or "-", e.state,
                key=str(row_index),
            )
            row_index += 1

    def on_input_changed(self, event: Input.Changed) -> None:
        if event.input.id == "search":
            self.apply_filter(event.value)

    def action_focus_search(self) -> None:
        self.query_one("#search", Input).focus()

    def action_refresh(self) -> None:
        self.refresh_data()

    def action_kill_selected(self) -> None:
        table = self.query_one(DataTable)
        if table.cursor_row is None:
            return
        try:
            row_key, _ = table.coordinate_to_cell_key(table.cursor_coordinate)
        except Exception:
            return
        row = table.get_row(row_key)
        command, pid = row[0], row[1]

        def handle_confirm(confirmed: bool | None) -> None:
            if not confirmed:
                return
            try:
                subprocess.run(["kill", "-9", str(pid)], check=True)
                self.query_one("#status", Static).update(f"✓ Killed {command} (PID {pid})")
            except subprocess.CalledProcessError as exc:
                self.query_one("#status", Static).update(
                    f"⚠ Could not kill PID {pid}: {exc}. Try running portscope with sudo."
                )
            self.refresh_data()

        self.push_screen(ConfirmKill(f"Kill {command} (PID {pid})?"), handle_confirm)


def main() -> None:
    if sys.platform not in ("darwin", "linux"):
        print("This tool targets macOS and Linux (uses lsof).")
        sys.exit(1)
    PortScopeApp().run()


if __name__ == "__main__":
    main()
