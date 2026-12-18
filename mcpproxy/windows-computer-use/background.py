"""Local stdio entry point for windows-computer-use-mcp, background subset only."""
import json
from ctypes import wintypes
from importlib.metadata import version
from typing import Literal

if version("windows-computer-use-mcp") != "0.4.3":
    raise RuntimeError("Review background operations before changing the installed version.")

from agy_computer_use import server as upstream, win32_core as win, input_ctrl, uia_forms
from mcp import types
from mcp.server.mcpserver import MCPServer
from mcp.server.mcpserver.exceptions import ToolError

app = MCPServer("windows-computer-use-background")
api = win.user32
api.IsChild.argtypes = [wintypes.HWND, wintypes.HWND]
api.IsChild.restype = wintypes.BOOL

def blocked(*args, **kwargs):
    raise ToolError("Foreground input, focus changes and cursor movement are disabled.")

# Shared user32 bindings within this process only. No system-wide hooks.
for symbol in ("SendInput", "SetCursorPos", "SetForegroundWindow", "BringWindowToTop",
               "SetFocus", "ShowWindow", "SetWindowPos", "AttachThreadInput",
               "mouse_event", "keybd_event", "OpenClipboard"):
    setattr(api, symbol, blocked)
input_ctrl._send_inputs = input_ctrl.focus_window = input_ctrl.restore_foreground_window = blocked

def check_target(hwnd):
    if not 0 < hwnd < 2**32 or hwnd == 65535 or not api.IsWindow(hwnd):
        raise ToolError("Invalid window handle. Refresh list_windows.")
    if not api.GetForegroundWindow() or win.is_window_or_process_foreground(hwnd):
        raise ToolError("Protected foreground application. No input sent.")

def scoped_child(hwnd):
    check_target(hwnd)
    child = win.get_window_focused_child(hwnd)
    if child != hwnd and not api.IsChild(hwnd, child):
        raise ToolError("Focused control is outside the requested window.")
    check_target(child)
    return child

input_ctrl.get_window_focused_child = scoped_child

for read in (upstream.list_windows, upstream.user_idle_status, upstream.inspect_ui):
    app.tool()(read)

@app.tool()
def capture_window(hwnd: int, client_only: bool = False, include_grid: bool = False,
                   annotate_elements: bool = False, max_width: int = 1600) -> list[types.ImageContent | types.TextContent]:
    """Capture a window by HWND without activating it. Returns PNG and metadata."""
    return upstream.capture_window(hwnd=hwnd, client_only=client_only, include_grid=include_grid,
                                   annotate_elements=annotate_elements, max_width=max_width)

@app.tool()
def click_element(hwnd: int, element_id: str) -> str:
    """Invoke an inspected control in a background app via UI Automation only."""
    check_target(hwnd)
    if not element_id or not element_id.strip():
        raise ToolError("Use an element ID from inspect_ui.")
    result = uia_forms.click_element(hwnd, element_id=element_id, fallback_to_sendinput=False,
                                     restore_cursor=False)
    return json.dumps(result, ensure_ascii=False)

@app.tool()
def background_click(hwnd: int, x: int, y: int, clicks: Literal[1, 2] = 1, client_coords: bool = True) -> str:
    """Post left click messages to a background window. Client coordinates by default."""
    check_target(hwnd)
    return upstream.click(hwnd=hwnd, x=x, y=y, clicks=clicks, client_coords=client_coords,
                          mode="message", focus=False, restore_cursor=False, restore_focus=False)

@app.tool()
def scroll(hwnd: int, delta: int) -> str:
    """Scroll a background window with window messages. Positive is up."""
    check_target(hwnd)
    return upstream.scroll(hwnd=hwnd, delta=delta, mode="message", restore_cursor=False)

@app.tool()
def background_type_text(hwnd: int, text: str) -> str:
    """Send text to a background app via window messages or UI Automation. Check delivery."""
    check_target(hwnd)
    result = input_ctrl.type_text(text=text, hwnd=hwnd, mode="background", focus=False,
                                  restore_focus=False, allow_global=False)
    if result.get("delivery") == "not_delivered":
        result["hint"] = "Background input unsupported. Stop here."
    return json.dumps(result, ensure_ascii=False)

@app.tool()
def background_press_key(hwnd: int, key: Literal["enter","tab","esc","left","right","up","down","home","end","backspace","delete","space"]) -> str:
    """Post one navigation or editing key to a background window."""
    check_target(hwnd)
    return upstream.press_keys(hwnd=hwnd, keys=key, mode="background", focus=False,
                               restore_focus=False, allow_global=False)

if __name__ == "__main__":
    app.run(transport="stdio")
