defmodule ElixirTorrentWebUIWeb.Plugs.LoopbackOnlyTest do
  # Changes application env, so it cannot run alongside other endpoint tests.
  use ElixirTorrentWebUIWeb.ConnCase, async: false

  setup do
    Application.put_env(:elixir_torrent_web_ui, :loopback_only, true)
    on_exit(fn -> Application.put_env(:elixir_torrent_web_ui, :loopback_only, false) end)
  end

  defp request(conn, host, origin \\ nil) do
    conn = %{conn | host: host}
    conn = if origin, do: put_req_header(conn, "origin", origin), else: conn
    post(conn, "/api/torrents", %{})
  end

  test "lets the launcher and the app's own pages through", %{conn: conn} do
    # 400 is the controller's answer to a missing path: the request arrived.
    assert request(conn, "127.0.0.1").status == 400
    assert request(conn, "localhost", "http://localhost:4000").status == 400
    assert request(conn, "[::1]", "http://[::1]:4000").status == 400
  end

  test "rejects a rebound host name", %{conn: conn} do
    assert request(conn, "attacker.example").status == 403
  end

  test "rejects a post from another site", %{conn: conn} do
    assert request(conn, "127.0.0.1", "https://attacker.example").status == 403
    assert request(conn, "127.0.0.1", "null").status == 403
  end

  test "is off outside the desktop app", %{conn: conn} do
    Application.put_env(:elixir_torrent_web_ui, :loopback_only, false)

    assert request(conn, "torrents.example").status == 400
  end
end
