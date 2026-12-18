defmodule ElixirTorrentWebUIWeb.TorrentsLiveTest do
  use ElixirTorrentWebUIWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    :ok = ElixirTorrentWebUI.UiState.put_locale("en")
    {:ok, conn: build_conn()}
  end

  test "the version line at the end of the page opens the project page", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(
             view,
             ~s(a#app-footer[href="https://github.com/daniboybye/ElixirTorrentWebUI"][target="_blank"]),
             "Daniel Urumov"
           )
  end

  test "with no torrents, one panel holds the drop target and the hint", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#empty-state")
    assert has_element?(view, "#empty-state label", "click to add")
    assert has_element?(view, "#empty-state-hint", "No active torrents.")
    refute has_element?(view, "#drop-zone")

    # The msgids quote `.torrent` in backticks; the page shows it without.
    refute render(element(view, "#empty-state")) =~ "`"
  end

  test "values worth copying stay selectable in the desktop app", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    render_click(element(view, "#open-settings"))

    assert has_element?(view, "#settings-download-folder-path[data-selectable]")
  end

  # A centred tooltip on a button at the right edge widens the page, even while
  # it is invisible, and the window scrolls sideways.
  test "tooltips of the buttons at the right edge open inwards", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    for button <- ["#open-settings", "#open-report"] do
      assert has_element?(view, ".tooltip.tooltip-end #{button}")
    end
  end

  test "Esc cancels the open dialog, and nothing listens without one", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    refute has_element?(view, "#dialog-escape")

    for {open, dialog} <- [
          {"#open-settings", "#settings-dialog"},
          {"#open-report", "#report-dialog"}
        ] do
      render_click(element(view, open))
      assert has_element?(view, dialog)

      view
      |> element("#dialog-escape")
      |> render_keydown(%{"key" => "Escape"})

      refute has_element?(view, dialog)
      refute has_element?(view, "#dialog-escape")
    end
  end

  test "Esc cancels only the dialog on top", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    render_click(element(view, "#open-settings"))
    render_click(element(view, "#open-report"))

    view
    |> element("#dialog-escape")
    |> render_keydown(%{"key" => "Escape"})

    refute has_element?(view, "#report-dialog")
    assert has_element?(view, "#settings-dialog")
  end

  test "Esc closes the video player before the dialog under it, then that one" do
    socket = %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, player: %{}, remove_dialog: %{}}
    }

    assert {:noreply, socket} =
             ElixirTorrentWebUIWeb.TorrentsLive.handle_event("close_top_dialog", %{}, socket)

    assert %{player: nil, remove_dialog: %{}} = socket.assigns

    socket = %{socket | assigns: Map.put(socket.assigns, :report_open, false)}
    socket = %{socket | assigns: Map.put(socket.assigns, :settings_open, false)}

    assert {:noreply, socket} =
             ElixirTorrentWebUIWeb.TorrentsLive.handle_event("close_top_dialog", %{}, socket)

    assert socket.assigns.remove_dialog == nil

    assert {:noreply, ^socket} =
             ElixirTorrentWebUIWeb.TorrentsLive.handle_event("close_top_dialog", %{}, socket)
  end

  test "renders lifetime totals and current aggregate rates in the top bar", %{conn: conn} do
    html =
      conn
      |> get(~p"/")
      |> html_response(200)

    assert html =~ ~s(id="aggregate-stats")
    assert html =~ "Transfer statistics"
    assert html =~ "Downloaded"
    assert html =~ "Uploaded"
    assert html =~ "Speed"
  end

  test "keeps executable JavaScript in external assets for CSP", %{conn: conn} do
    html =
      conn
      |> get(~p"/")
      |> html_response(200)

    assert html =~ ~s(src="/assets/js/app.js")
    refute html =~ ~r/<script(?![^>]*\bsrc=)[^>]*>\s*\S/s
  end

  test "applies the pushed theme through the LiveView hook payload" do
    source = File.read!("assets/js/app.js")

    # push_event/3 delivers "set-theme" to the hook callback with the payload as
    # its argument. The window listener that used to mirror it read
    # event.target.dataset.phxTheme, which throws because event.target is window,
    # so server-driven theme sync silently never applied. Keep the hook as the
    # single consumer, and keep the toggle going through the server, which
    # answers the "toggle_theme" click with its own "set-theme" push.
    assert source =~ ~s|handleEvent("set-theme"|
    refute source =~ "phx:set-theme"
    refute source =~ "phx:toggle-theme"
    refute source =~ "dataset.phxTheme"
  end

  test "validates pasted magnet links before starting ingest", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert render_click(view, "add_magnet", %{"magnet" => ""}) =~
             "Paste a magnet link"

    assert render_click(view, "add_magnet", %{"magnet" => "not-a-magnet"}) =~
             "Not a valid magnet link"

    assert render_click(view, "add_magnet", %{"error" => "clipboard"}) =~
             "Could not read clipboard"
  end

  test "resets lifetime statistics from Settings", %{conn: conn} do
    original = :sys.get_state(ElixirTorrentWebUI.StatsStore)

    on_exit(fn ->
      :sys.replace_state(ElixirTorrentWebUI.StatsStore, fn _state -> original end)
      ElixirTorrentWebUI.StatsStore.persist_state()
    end)

    :sys.replace_state(ElixirTorrentWebUI.StatsStore, fn state ->
      %{state | total_downloaded: 4_096, total_uploaded: 2_048, dirty?: true}
    end)

    {:ok, view, html} = live(conn, ~p"/")
    assert html =~ "4 KB"
    assert html =~ "2 KB"

    view
    |> element("#open-settings")
    |> render_click()

    assert has_element?(view, "#settings-reset-statistics", "Reset Statistics")

    html =
      view
      |> element("#settings-reset-statistics")
      |> render_click()

    assert html =~ "Transfer statistics reset"
    assert ElixirTorrentWebUI.StatsStore.get() == %{total_downloaded: 0, total_uploaded: 0}
  end

  test "hides the Delete log files button outside Debug", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    render_click(element(view, "#open-settings"))

    refute has_element?(view, "#settings-delete-log-files")
    assert render_click(view, "delete_log_files", %{}) =~ "Settings"
  end

  describe "in Debug" do
    setup do
      previous = Application.get_env(:elixir_torrent_web_ui, :debug_tools)
      Application.put_env(:elixir_torrent_web_ui, :debug_tools, true)

      on_exit(fn ->
        if is_nil(previous),
          do: Application.delete_env(:elixir_torrent_web_ui, :debug_tools),
          else: Application.put_env(:elixir_torrent_web_ui, :debug_tools, previous)
      end)
    end

    test "deletes log files from Settings", %{conn: conn} do
      root = ElixirTorrentWebUI.DataDir.root()
      File.mkdir_p!(root)
      log = Path.join(root, "server.log")
      rotated = log <> ".1"
      File.write!(log, "line\n")
      File.write!(rotated, "old\n")

      on_exit(fn ->
        File.rm(log)
        File.rm(rotated)
      end)

      {:ok, view, _html} = live(conn, ~p"/")
      render_click(element(view, "#open-settings"))

      assert has_element?(view, "#settings-delete-log-files", "Delete log files")

      html = render_click(element(view, "#settings-delete-log-files"))

      assert html =~ "Log files deleted"
      assert File.read!(log) == ""
      refute File.exists?(rotated)
    end
  end

  test "renders lazy image thumbnails and an OS-open fallback" do
    torrent_id = String.duplicate("A", 40)

    preview =
      render_component(&ElixirTorrentWebUIWeb.TorrentsLive.torrent_file_leading/1,
        file: file_row("cover.jpg"),
        torrent_id: torrent_id
      )

    assert preview =~ ~s(id="torrent-file-image-#{torrent_id}-7")
    assert preview =~ ~s(src="/media/#{torrent_id}/7/preview")
    assert preview =~ ~s(loading="lazy")
    assert preview =~ ~s(decoding="async")

    fallback =
      render_component(&ElixirTorrentWebUIWeb.TorrentsLive.torrent_file_leading/1,
        file: file_row("capture.heic"),
        torrent_id: torrent_id
      )

    assert fallback =~ "hero-photo"
    refute fallback =~ "<img"
  end

  test "reports image open failures without accepting arbitrary paths", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html =
      render_click(view, "open_image", %{
        "torrent_id" => String.duplicate("0", 40),
        "file_index" => "0"
      })

    assert html =~ "Could not open this image"
  end

  test "locale route remounts UI in Bulgarian without manual reload", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Settings"
    assert html_response(conn, 200) =~ "Add torrent"

    conn = get(conn, ~p"/locale/bg")
    assert redirected_to(conn) == ~p"/"
    conn = get(recycle(conn), redirected_to(conn))

    html = html_response(conn, 200)

    assert html =~ "Настройки"
    assert html =~ "Добави торент"
    assert html =~ "Версия"
    refute html =~ ~r/>Settings</
  end

  test "locale route can switch back to English", %{conn: conn} do
    :ok = ElixirTorrentWebUI.UiState.put_locale("bg")

    conn = get(conn, ~p"/locale/bg")
    assert redirected_to(conn) == ~p"/"
    conn = get(recycle(conn), redirected_to(conn))

    assert html_response(conn, 200) =~ "Настройки"

    conn = get(conn, ~p"/locale/en")
    assert redirected_to(conn) == ~p"/"
    conn = get(recycle(conn), redirected_to(conn))

    html = html_response(conn, 200)

    assert html =~ "Settings"
    assert html =~ "Add torrent"
    refute html =~ "Настройки"
  end

  test "top-bar report button opens the report dialog with an empty form", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")
    refute html =~ ~s(id="report-dialog")
    assert html =~ ~s(id="open-report")

    html =
      view
      |> element("#open-report")
      |> render_click()

    assert html =~ ~s(id="report-dialog")
    assert html =~ "Report a problem"
    assert html =~ ~s(id="report-category")
    assert html =~ ~s(id="report-magnet")
    assert html =~ ~s(id="report-submit")
    refute html =~ "From this torrent"
  end

  test "report submit URL updates as the user fills the form", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> element("#open-report")
    |> render_click()

    html =
      view
      |> form("#report-form", %{
        "category" => "no-peers",
        "description" => "Peers stay at zero.",
        "magnet" => "magnet:?xt=urn:btih:aaaa"
      })
      |> render_change()

    assert html =~ "https%3A%2F%2Fgithub.com%2Fdaniboybye%2FElixirTorrentWebUI" or
             html =~ "https://github.com/daniboybye/ElixirTorrentWebUI/issues/new?"

    assert html =~ URI.encode_www_form("Peers stay at zero.")
    assert html =~ "no-peers" or html =~ URI.encode_www_form("No peers are found")
  end

  test "closing the report dialog resets the form", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> element("#open-report")
    |> render_click()

    view
    |> form("#report-form", %{"description" => "abc"})
    |> render_change()

    view
    |> element("#report-cancel")
    |> render_click()

    reopened =
      view
      |> element("#open-report")
      |> render_click()

    refute reopened =~ "abc"
  end

  test "attaching a .torrent to the report keeps the LiveView alive and shows the summary",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> element("#open-report")
    |> render_click()

    upload =
      file_input(view, "#report-form", :report_torrent, [
        %{
          name: "report-me.torrent",
          content: torrent_bytes("report-me.txt"),
          type: "application/x-bittorrent"
        }
      ])

    html = render_upload(upload, "report-me.torrent")

    assert html =~ "report-me.txt"
    assert html =~ ~s(id="report-torrent-clear")
    assert render(view) =~ ~s(id="report-dialog")
  end

  test "an unreadable .torrent attachment flashes an error instead of crashing", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> element("#open-report")
    |> render_click()

    upload =
      file_input(view, "#report-form", :report_torrent, [
        %{
          name: "broken.torrent",
          content: "not bencoded at all",
          type: "application/x-bittorrent"
        }
      ])

    html = render_upload(upload, "broken.torrent")

    assert html =~ "Could not read that .torrent file"
    assert render(view) =~ ~s(id="report-dialog")
  end

  test "icon-only top-bar buttons carry a tooltip and share one size", %{conn: conn} do
    html =
      conn
      |> get(~p"/")
      |> html_response(200)

    for tip <- ["Toggle theme", "Settings", "Report a problem"] do
      assert html =~ ~s(data-tip="#{tip}")
    end

    # Theme / Settings / Report are icon-only: their label lives in the tooltip
    # and the accessible name, never as visible text next to the icon.
    refute html =~ ~r/>\s*Report a problem\s*</
    refute html =~ ~r/>\s*Settings\s*</

    for id <- ["open-settings", "open-report"] do
      assert html =~ ~r/id="#{id}"[^>]*class="[^"]*\bsize-9\b/s
    end

    # The theme control is a two-position switch, as tall as the other buttons.
    assert html =~ ~r/id="toggle-theme"[^>]*class="[^"]*\bh-9\b/s
  end

  test "Paste magnet & Go and Add torrent carry their own visible label, not a tooltip",
       %{conn: conn} do
    html =
      conn
      |> get(~p"/")
      |> html_response(200)

    refute html =~ ~s(data-tip="Paste magnet &amp; Go")
    refute html =~ ~s(data-tip="Add torrent")
    assert html =~ ~s(id="paste-magnet-go")
    assert html =~ "Paste magnet &amp; Go"
    assert html =~ "Add torrent"
  end

  test "the top bar can give up its labels instead of overflowing", %{conn: conn} do
    html =
      conn
      |> get(~p"/")
      |> html_response(200)

    document = LazyHTML.from_document(html)
    class = &LazyHTML.attribute(LazyHTML.query(document, &1), "class")

    # The magnet label is the last to go: the button shrinks and cuts it short.
    assert [magnet] = class.("#paste-magnet-go")
    assert "min-w-0" in String.split(magnet)
    assert "shrink!" in String.split(magnet)

    assert document
           |> LazyHTML.query("#paste-magnet-go .truncate")
           |> LazyHTML.text() == "Paste magnet & Go"

    # The app name, the totals and "Add torrent" switch at the same width.
    assert ["max-[1180px]:hidden"] = class.("#add-torrent-form label span:last-child")

    for selector <- ["#app-name", "#aggregate-stats [title^='All-time']"],
        classes <- class.(selector) do
      assert "max-[1180px]:hidden" in String.split(classes)
    end
  end

  test "dismissing the default-handler prompt keeps the page alive", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html = render_click(view, "dismiss_default_prompt", %{})

    assert html =~ ~s(id="torrents-live")
    refute html =~ ~s(id="default-handler-prompt")
  end

  test "clicking Set as default without a packaged launcher surfaces an error, not a crash",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html = render_click(view, "request_default_handler", %{})

    assert html =~ "only available in the packaged app" or
             html =~ "only available on macOS and Windows"

    assert Process.alive?(view.pid)
  end

  defp torrent_bytes(name) do
    Bento.encode!(%{
      "announce" => "http://tracker.example/announce",
      "info" => %{
        "length" => 4_096,
        "name" => name,
        "piece length" => 16_384,
        "pieces" => :binary.copy(<<0>>, 20)
      }
    })
  end

  defp file_row(name) do
    %ElixirTorrentWebUI.Engine.FileRow{
      index: 7,
      path: "album/#{name}",
      name: name,
      length: 1_024,
      downloaded: 1_024,
      progress: 100.0,
      complete?: true
    }
  end
end
