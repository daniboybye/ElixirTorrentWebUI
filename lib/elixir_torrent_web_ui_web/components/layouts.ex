defmodule ElixirTorrentWebUIWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use ElixirTorrentWebUIWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    assigns = assign(assigns, :app_version, app_version())

    ~H"""
    <main class="flex min-h-dvh flex-col px-4 pt-3 pb-3.5 text-ui-text sm:px-6 lg:px-8">
      <div class="mx-auto flex w-full max-w-7xl flex-1 flex-col">
        {render_slot(@inner_block)}
      </div>

      <a
        id="app-footer"
        href="https://github.com/daniboybye/ElixirTorrentWebUI"
        target="_blank"
        rel="noopener noreferrer"
        class="mx-auto mt-3.5 block text-center text-[11.5px] text-ui-muted hover:underline"
      >
        <span id="app-version">
          {ElixirTorrentWebUI.AppName.get()} {gettext("Version %{version}", version: @app_version)},
        </span>
        <span id="app-creator">{gettext("Creator:")} Daniel Urumov</span>
      </a>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @spec app_version() :: String.t()
  defp app_version do
    Application.spec(:elixir_torrent_web_ui, :vsn) |> to_string()
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
