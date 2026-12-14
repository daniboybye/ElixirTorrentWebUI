defmodule ElixirTorrentWebUI.AppNameTest do
  use ExUnit.Case, async: false

  alias ElixirTorrentWebUI.AppName

  setup do
    previous = Application.get_env(:elixir_torrent_web_ui, :app_name)
    on_exit(fn -> Application.put_env(:elixir_torrent_web_ui, :app_name, previous) end)
  end

  test "is ElixirTorrent Web unless the launcher names itself" do
    Application.put_env(:elixir_torrent_web_ui, :app_name, nil)
    assert AppName.get() == "ElixirTorrent Web"

    Application.put_env(:elixir_torrent_web_ui, :app_name, "ElixirTorrent")
    assert AppName.get() == "ElixirTorrent"
  end
end
