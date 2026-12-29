#!/usr/bin/env python3
"""Сквозная проверка совместимого helper avedo-mcp-legacy без запуска Avedo.

Поднимает фальшивый Unix-socket API Avedo во временном каталоге, запускает
legacy helper (SDK 0.12.1, handshake-протокол) по stdio и проверяет initialize,
порядок tools/list, проксирование tools/call, ошибки и выход по EOF.
"""
import json
import os
import queue
import socket
import subprocess
import sys
import tempfile
import threading
import time

EXPECTED_TOOLS = [
    "avedo_search",
    "avedo_list_tasks",
    "avedo_get_task",
    "avedo_list_projects",
    "avedo_get_project",
    "avedo_list_companies",
    "avedo_get_company",
    "avedo_list_people",
    "avedo_get_person",
    "avedo_create_task",
    "avedo_update_task",
    "avedo_move_task",
    "avedo_delete_task",
]


class FakeAvedoServer:
    def __init__(self, directory: str, token: str):
        self.directory = directory
        self.token = token
        self.socket_path = os.path.join(directory, "mcp.sock")
        self.requests = []
        self.responder = None
        self._stop = threading.Event()
        self._sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._sock.bind(self.socket_path)
        os.chmod(self.socket_path, 0o600)
        self._sock.listen(16)
        self._sock.settimeout(0.2)
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def _serve(self):
        while not self._stop.is_set():
            try:
                conn, _ = self._sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle, args=(conn,), daemon=True).start()

    def _handle(self, conn):
        with conn:
            data = b""
            while b"\n" not in data:
                chunk = conn.recv(4096)
                if not chunk:
                    break
                data += chunk
            line = data.split(b"\n", 1)[0]
            try:
                req = json.loads(line)
            except Exception:
                return
            self.requests.append(req)
            if req.get("auth") != self.token:
                resp = {
                    "v": 1,
                    "id": req.get("id", ""),
                    "ok": False,
                    "error": {"code": "unauthorized", "message": "Неверный токен MCP."},
                }
            elif self.responder is not None:
                resp = self.responder(req)
            else:
                resp = {
                    "v": 1,
                    "id": req.get("id", ""),
                    "ok": True,
                    "result": {
                        "tool": req.get("tool"),
                        "arguments": req.get("arguments"),
                    },
                }
            conn.sendall((json.dumps(resp, ensure_ascii=False) + "\n").encode())

    def close(self):
        self._stop.set()
        try:
            self._sock.close()
        except OSError:
            pass
        try:
            os.unlink(self.socket_path)
        except OSError:
            pass


class MCPProc:
    def __init__(self, path, env):
        self.p = subprocess.Popen(
            [path],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
            env=env,
        )
        self.q = queue.Queue()
        self.err = []
        threading.Thread(target=self._reader, daemon=True).start()
        threading.Thread(target=self._err_reader, daemon=True).start()

    def _reader(self):
        for line in self.p.stdout:
            self.q.put(line)

    def _err_reader(self):
        for line in self.p.stderr:
            self.err.append(line.rstrip())

    def send(self, obj):
        self.p.stdin.write(json.dumps(obj) + "\n")
        self.p.stdin.flush()

    def request(self, obj, want_id, timeout=10):
        self.send(obj)
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                line = self.q.get(timeout=deadline - time.time())
            except queue.Empty:
                break
            line = line.strip()
            if not line:
                continue
            msg = json.loads(line)
            if msg.get("id") == want_id:
                return msg
        raise TimeoutError(f"нет ответа на id={want_id}")

    def notify(self, obj):
        self.send(obj)

    def close(self):
        try:
            self.p.stdin.close()
        except Exception:
            pass
        try:
            self.p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.p.terminate()
            try:
                self.p.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.p.kill()


def assert_tool_list(msg):
    assert "result" in msg, msg
    tools = msg["result"]["tools"]
    names = [tool["name"] for tool in tools]
    assert names == EXPECTED_TOOLS, names
    for index, tool in enumerate(tools):
        annotations = tool.get("annotations") or {}
        expected_read_only = index < len(EXPECTED_TOOLS) - 4
        assert annotations.get("readOnlyHint") is expected_read_only, tool
        schema = tool.get("inputSchema", {})
        assert schema.get("type") == "object", tool
        assert isinstance(schema.get("properties", {}), dict), tool
    return tools


def run(helper_path, directory, env_extra=None):
    env = dict(os.environ)
    env["AVEDO_MCP_DIR"] = directory
    if env_extra:
        env.update(env_extra)
    return MCPProc(helper_path, env)


def initialize(proc, request_id):
    msg = proc.request(
        {
            "jsonrpc": "2.0",
            "id": request_id,
            "method": "initialize",
            "params": {
                "protocolVersion": "2025-11-25",
                "capabilities": {},
                "clientInfo": {"name": "avedo-test", "version": "1.0"},
            },
        },
        request_id,
    )
    assert "result" in msg, msg
    proc.notify({"jsonrpc": "2.0", "method": "notifications/initialized"})
    return msg


def main():
    if len(sys.argv) > 1:
        helper = sys.argv[1]
    else:
        helper = os.path.join(
            os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
            "legacy",
            ".build",
            "release",
            "avedo-mcp-legacy",
        )
    assert os.path.exists(helper), helper

    directory = tempfile.mkdtemp(prefix="avml-", dir="/tmp")
    token = os.urandom(16).hex()
    token_file = os.path.join(directory, "mcp.auth")
    with open(token_file, "w") as handle:
        handle.write(token)
    os.chmod(token_file, 0o600)

    server = FakeAvedoServer(directory, token)
    try:
        proc = run(helper, directory)
        try:
            initialize(proc, 1)
            msg = proc.request(
                {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
                2,
            )
            assert_tool_list(msg)

            msg = proc.request(
                {
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "tools/call",
                    "params": {
                        "name": "avedo_get_task",
                        "arguments": {"id": "T-1"},
                    },
                },
                3,
            )
            result = msg["result"]
            assert not result.get("isError", False), result
            payload = json.loads(result["content"][0]["text"])
            assert payload == {"tool": "avedo_get_task", "arguments": {"id": "T-1"}}, payload
            assert result.get("structuredContent") == payload, result

            # Ошибка инструмента приходит как isError, а не падение helper.
            server.responder = lambda req: {
                "v": 1,
                "id": req["id"],
                "ok": False,
                "error": {"code": "not_found", "message": "Задача не найдена."},
            }
            msg = proc.request(
                {
                    "jsonrpc": "2.0",
                    "id": 4,
                    "method": "tools/call",
                    "params": {"name": "avedo_get_task", "arguments": {"id": "T-404"}},
                },
                4,
            )
            result = msg["result"]
            assert result.get("isError") is True, result
            assert "Задача не найдена." in result["content"][0]["text"], result

            # Неизвестный инструмент не уходит в локальный API.
            before = len(server.requests)
            msg = proc.request(
                {
                    "jsonrpc": "2.0",
                    "id": 5,
                    "method": "tools/call",
                    "params": {"name": "avedo_run_command", "arguments": {"id": "T-1"}},
                },
                5,
            )
            result = msg["result"]
            assert result.get("isError") is True, result
            assert "Unknown tool" in result["content"][0]["text"], result
            assert len(server.requests) == before, "неизвестный инструмент дошёл до API"

            # Перенос и удаление проксируются в локальный API как есть.
            server.responder = None
            msg = proc.request(
                {
                    "jsonrpc": "2.0",
                    "id": 6,
                    "method": "tools/call",
                    "params": {
                        "name": "avedo_move_task",
                        "arguments": {"id": "T-1", "column": "done"},
                    },
                },
                6,
            )
            result = msg["result"]
            assert not result.get("isError", False), result
            payload = json.loads(result["content"][0]["text"])
            assert payload == {
                "tool": "avedo_move_task",
                "arguments": {"id": "T-1", "column": "done"},
            }, payload

            msg = proc.request(
                {
                    "jsonrpc": "2.0",
                    "id": 7,
                    "method": "tools/call",
                    "params": {
                        "name": "avedo_delete_task",
                        "arguments": {"id": "T-1"},
                    },
                },
                7,
            )
            result = msg["result"]
            assert not result.get("isError", False), result
            payload = json.loads(result["content"][0]["text"])
            assert payload == {
                "tool": "avedo_delete_task",
                "arguments": {"id": "T-1"},
            }, payload

            # Токен и аргументы дошли до локального API.
            assert server.requests, "локальный API не вызывался"
            assert all(req.get("auth") == token for req in server.requests)
            assert any(req.get("tool") == "avedo_get_task" for req in server.requests)

            # Выход по EOF/stdin: закрываем stdin и ждём код 0.
            proc.p.stdin.close()
            code = proc.p.wait(timeout=5)
            assert code == 0, f"код выхода {code}, stderr: {proc.err}"
        finally:
            proc.close()
    finally:
        server.close()

    # Avedo недоступен (нет сокета): понятная ошибка isError, helper жив.
    other = tempfile.mkdtemp(prefix="avmu-", dir="/tmp")
    with open(os.path.join(other, "mcp.auth"), "w") as handle:
        handle.write(token)
    os.chmod(os.path.join(other, "mcp.auth"), 0o600)
    proc = run(helper, other)
    try:
        initialize(proc, 1)
        msg = proc.request(
            {
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/call",
                "params": {"name": "avedo_list_tasks", "arguments": {}},
            },
            2,
        )
        result = msg["result"]
        assert result.get("isError") is True, result
        text = result["content"][0]["text"]
        assert "Avedo недоступен" in text, text
    finally:
        proc.close()

    print("OK: avedo-mcp-legacy helper прошёл сквозную проверку (handshake, порядок, ошибки, EOF).")


if __name__ == "__main__":
    main()
