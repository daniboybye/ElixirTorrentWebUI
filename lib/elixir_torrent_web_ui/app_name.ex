defmodule ElixirTorrentWebUI.AppName do
  @moduledoc """
  The product name shown in the UI. One release serves both "ElixirTorrent Web"
  and the Mac App Store app "ElixirTorrent", whose launcher passes its own name.
  """

  @default "ElixirTorrent Web"

  @spec get() :: String.t()
  def get, do: Application.get_env(:elixir_torrent_web_ui, :app_name) || @default
end
