defmodule ElixirTorrentWebUI.ApplicationTest do
  # Stops the whole application, so nothing may run beside it.
  use ExUnit.Case, async: false

  setup do
    previous_cwd = File.cwd!()
    tmp = Path.join(System.tmp_dir!(), "et_webui_stop_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    # The engine writes its sessions under the current directory.
    File.cd!(tmp)

    on_exit(fn ->
      File.cd!(previous_cwd)
      {:ok, _} = Application.ensure_all_started(:elixir_torrent_web_ui)
      File.rm_rf!(tmp)
    end)

    %{tmp: tmp}
  end

  test "stopping the application saves and stops the running torrents", %{tmp: tmp} do
    {path, hash} = write_torrent!(tmp)
    on_exit(fn -> ElixirTorrent.remove(hash) end)
    assert {:ok, _} = ElixirTorrent.download(path, download_dir: tmp, resume: :skip)

    assert :ok = Application.stop(:elixir_torrent_web_ui)

    assert {:ok, %{left: 42}} = Torrent.Session.load(hash)
    refute hash in ElixirTorrent.list()
  end

  defp write_torrent!(dir) do
    info = %{
      "length" => 42,
      "name" => "stop.bin",
      "piece length" => 16_384,
      "pieces" => :crypto.hash(:sha, :binary.copy(<<0>>, 42)),
      "private" => 1
    }

    path = Path.join(dir, "stop.torrent")
    File.write!(path, Bento.encode!(%{"info" => info}))
    {path, :crypto.hash(:sha, Bento.encode!(info))}
  end
end
