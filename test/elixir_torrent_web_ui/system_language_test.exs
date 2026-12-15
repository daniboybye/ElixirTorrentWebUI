defmodule ElixirTorrentWebUI.SystemLanguageTest do
  # Changes the process environment the running UI state and requests read.
  use ElixirTorrentWebUIWeb.ConnCase, async: false

  alias ElixirTorrentWebUI.{Languages, NativeStrings, UiState}

  @variable "ELIXIR_TORRENT_SYSTEM_LANGUAGES"

  setup do
    original = :sys.get_state(UiState)

    on_exit(fn ->
      System.delete_env(@variable)
      :sys.replace_state(UiState, fn _ -> original end)
    end)
  end

  test "picks the first supported system language, with regional variants and aliases" do
    assert Languages.match(["bg-BG", "en-GB"]) == "bg"
    assert Languages.match(["xx-XX", "pt-BR"]) == "pt"
    assert Languages.match(["zh-Hant-TW"]) == "zh"
    assert Languages.match(["nb-NO"]) == "no"
    assert Languages.match(["fil"]) == "tl"
    assert Languages.match(["xx"]) == "en"
    assert Languages.match([]) == "en"
  end

  test "reports a system language only where the launcher passes one" do
    assert UiState.system_locale(fn _ -> nil end) == nil
    assert UiState.system_locale(fn _ -> "de-DE,en-US" end) == "de"
  end

  test "the page follows the system language until one is picked", %{conn: conn} do
    System.put_env(@variable, "bg-BG,en-GB")

    :sys.replace_state(UiState, &%{&1 | locale: "bg", locale_chosen: false})

    html =
      conn
      |> init_test_session(%{"locale" => "de"})
      |> get(~p"/")
      |> html_response(200)

    assert html =~ ~s(<html lang="bg">)
    assert html =~ "Настройки"
  end

  test "saving the language already in use does not count as picking one" do
    :sys.replace_state(UiState, &%{&1 | locale: "bg", locale_chosen: false})

    :ok = UiState.put_locale("bg")
    refute UiState.get().locale_chosen

    :ok = UiState.put_locale("fr")
    assert %{locale: "fr", locale_chosen: true} = UiState.get()
  end

  test "carries the app's menu texts in the page", %{conn: conn} do
    html =
      conn
      |> get(~p"/")
      |> html_response(200)

    assert html =~ ~s(<meta name="native-strings")
    Gettext.put_locale(ElixirTorrentWebUIWeb.Gettext, "bg")

    assert %{"cut" => "Изрязване", "settings" => "Настройки…"} = NativeStrings.all()
    assert NativeStrings.all()["about"] =~ ElixirTorrentWebUI.AppName.get()
  end

  test "every language has every menu text" do
    Gettext.put_locale(ElixirTorrentWebUIWeb.Gettext, "en")
    english = NativeStrings.all()

    for %{code: code} <- Languages.list(), code != "en" do
      Gettext.put_locale(ElixirTorrentWebUIWeb.Gettext, code)
      strings = NativeStrings.all()

      for key <- ["privacy", "neutral", "licenses", "privacyPolicy", "privacyUnavailable"] do
        refute strings[key] == english[key], "#{code} has no #{key}"
      end
    end
  end
end
