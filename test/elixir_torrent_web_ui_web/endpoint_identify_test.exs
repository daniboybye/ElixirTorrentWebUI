defmodule ElixirTorrentWebUIWeb.EndpointIdentifyTest do
  use ElixirTorrentWebUIWeb.ConnCase, async: false

  # The Mac launchers look for this header before they use a server that
  # already listens on their port.
  test "marks every response as this app's", %{conn: conn} do
    assert get_resp_header(get(conn, "/api/torrents"), "x-elixir-torrent") == ["1"]
  end
end
