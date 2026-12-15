defmodule ElixirTorrentWebUI.NativeStrings do
  @moduledoc """
  Texts of the macOS app's menus, About window and dialogs.

  The app reads them from the page, so they come from the same gettext
  catalogs and follow the language of the page.
  """

  use Gettext, backend: ElixirTorrentWebUIWeb.Gettext

  alias ElixirTorrentWebUI.AppName

  @spec all() :: %{String.t() => String.t()}
  def all do
    app = AppName.get()

    version =
      :elixir_torrent_web_ui
      |> Application.spec(:vsn)
      |> to_string()

    %{
      "about" => gettext("About %{app}", app: app),
      "settings" => gettext("Settings") <> "…",
      "hide" => gettext("Hide %{app}", app: app),
      "quit" => gettext("Quit %{app}", app: app),
      "file" => gettext("File"),
      "addTorrent" => gettext("Add torrent") <> "…",
      "addMagnet" => gettext("Add Magnet from Clipboard"),
      "edit" => gettext("Edit"),
      "cut" => gettext("Cut"),
      "copy" => gettext("Copy"),
      "paste" => gettext("Paste"),
      "selectAll" => gettext("Select All"),
      "window" => gettext("Window"),
      "minimize" => gettext("Minimize"),
      "close" => gettext("Close"),
      "help" => gettext("Help"),
      "report" => gettext("Report a problem") <> "…",
      "ok" => gettext("OK"),
      "cancel" => gettext("Cancel"),
      "version" => gettext("Version %{version}", version: version),
      "openSource" => gettext("Open source, MIT License."),
      "engine" => gettext("Engine:"),
      "builtWith" => gettext("Built with Elixir/OTP, Phoenix LiveView and Swift."),
      "neutral" =>
        gettext(
          "A neutral BitTorrent client. It does not index, host or recommend content: share only what you have the right to."
        ),
      "privacy" =>
        gettext(
          "No analytics, no telemetry. Your data stays on this Mac; trackers and peers see your IP address."
        ),
      "licenses" => gettext("Third-Party Licenses"),
      "privacyPolicy" => gettext("Privacy Policy"),
      "privacyUnavailable" =>
        gettext("The privacy policy could not be loaded. Check your internet connection.")
    }
  end
end
