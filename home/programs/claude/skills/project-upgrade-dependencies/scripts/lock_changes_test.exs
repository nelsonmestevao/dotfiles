#!/usr/bin/env nix-shell
#! nix-shell -I nixpkgs=channel:nixos-26.11
#! nix-shell -p beamPackages.elixir_1_20 curl gh git
#! nix-shell -i elixir
#
# The tests of lock_changes.ex. They need only Nix:
#
#     ~/.agents/skills/project-upgrade-dependencies/scripts/lock_changes_test.exs
#
# Run from the root of an Elixir project, they also read its own lock files.

Code.require_file("lock_changes.ex", __DIR__)
ExUnit.start()

defmodule LockChangesTest do
  # The script reads the lock files to list what an
  # upgrade moved. These tests keep that reading right, most of all when bun or
  # Mix changes a lock file's format.
  use ExUnit.Case, async: true

  describe "bun_packages/2" do
    @bun_lock """
    {
      "lockfileVersion": 1,
      "workspaces": {
        "": {
          "dependencies": {
            "lucide-react": "^1.84.0",
          },
        },
      },
      "packages": {
        "@tanstack/react-query": ["@tanstack/react-query@5.108.4", "", { "dependencies": { "@tanstack/query-core": "5.108.4" } }, "sha512-GlTa=="],

        "lucide-react": ["lucide-react@1.84.0", "", {}, "sha512-kTIK=="],

        "recharts/eventemitter3": ["eventemitter3@5.0.1", "", {}, "sha512-GWkB=="],
      }
    }
    """

    test "reads each package's name and version" do
      assert LockChanges.bun_packages(@bun_lock) == %{
               "@tanstack/react-query" => {"@tanstack/react-query", "5.108.4"},
               "lucide-react" => {"lucide-react", "1.84.0"},
               "recharts/eventemitter3" => {"eventemitter3", "5.0.1"}
             }
    end

    test "does not take a version range in package.json's copy for a package" do
      refute match?(%{"lucide-react" => {_, "^1.84.0"}}, LockChanges.bun_packages(@bun_lock))
    end

    test "an empty file has no packages" do
      assert LockChanges.bun_packages("") == %{}
    end

    test "raises when a lock file with text gives no package" do
      assert_raise Mix.Error, ~r/Has bun changed the lock file format/, fn ->
        LockChanges.bun_packages(~s({"lockfileVersion": 2, "packages": []}), "app/bun.lock")
      end
    end

    # If bun writes a new format, this fails before the script miscounts.
    test "reads every real bun.lock of this project" do
      for dir <- LockChanges.npm_dirs() do
        lock = Path.join(dir, "bun.lock")
        json = dir |> Path.join("package.json") |> File.read!() |> JSON.decode!()
        packages = lock |> File.read!() |> LockChanges.bun_packages(lock)
        named = Map.merge(json["dependencies"] || %{}, json["devDependencies"] || %{})

        for {name, _range} <- named do
          assert {^name, version} = packages[name]
          assert {:ok, _} = Version.parse(version)
        end
      end
    end
  end

  describe "hex_packages/2" do
    test "reads Hex and git packages" do
      lock = """
      %{
        "ash": {:hex, :ash, "3.39.0", "b9895817", [:mix], [], "hexpm", "f00"},
        "localize_sql": {:hex, :localize_sql, "1.2.0", "abc", [:mix], [], "hexpm", "def"},
        "heroicons": {:git, "https://github.com/tailwindlabs/heroicons.git", "0435d4ca364a608cc75e2f8683d374e55abbae26", [tag: "v2.2.0"]}
      }
      """

      assert LockChanges.hex_packages(lock) == %{
               ash: {"ash", "3.39.0"},
               localize_sql: {"localize_sql", "1.2.0"},
               heroicons: {"heroicons", "0435d4ca364a"}
             }
    end

    if File.exists?("mix.lock") do
      test "reads the real mix.lock" do
        packages = LockChanges.hex_packages(File.read!("mix.lock"))

        assert Enum.any?(packages, fn {_, {_, version}} ->
                 match?({:ok, _}, Version.parse(version))
               end)
      end
    end

    test "raises when the file holds no package" do
      assert_raise Mix.Error, ~r/Could not read any package/, fn ->
        LockChanges.hex_packages("%{}")
      end
    end
  end

  describe "changes/2" do
    test "lists what moved, what is new and what is gone, and nothing else" do
      old = %{"a" => {"a", "1.0.0"}, "b" => {"b", "2.0.0"}, "gone" => {"gone", "0.1.0"}}
      new = %{"a" => {"a", "1.0.1"}, "b" => {"b", "2.0.0"}, "fresh" => {"fresh", "3.0.0"}}

      assert LockChanges.changes(old, new) == [
               {"a", "a", "1.0.0", "1.0.1"},
               {"fresh", "fresh", nil, "3.0.0"},
               {"gone", "gone", "0.1.0", nil}
             ]
    end
  end

  describe "github/1" do
    test "reads every way a package writes its repository" do
      for url <- [
            "https://github.com/ash-project/ash",
            "https://github.com/ash-project/ash/blob/main/CHANGELOG.md",
            "git+https://github.com/ash-project/ash.git",
            "git://github.com/ash-project/ash.git",
            "git+ssh://git@github.com/ash-project/ash.git",
            "git@github.com:ash-project/ash.git",
            "github:ash-project/ash",
            "ash-project/ash"
          ] do
        assert LockChanges.github(url) == "https://github.com/ash-project/ash", url
      end
    end

    test "keeps dots in a repository's name" do
      assert LockChanges.github("https://github.com/Leaflet/Leaflet.markercluster") ==
               "https://github.com/Leaflet/Leaflet.markercluster"
    end

    test "is nil for an address that is not on GitHub" do
      assert LockChanges.github("https://gitlab.com/some/project") == nil
      assert LockChanges.github("https://hexdocs.pm/cachex") == nil
    end
  end

  describe "cut_changelog/3" do
    test "takes the versions after the old one, up to and including the new one" do
      changelog = """
      # Changelog

      ## v1.3.0 (2026-12-01)

      Not installed yet.

      ## v1.2.0 (2026-11-01)

      ### Bug fixes

      * Fixes B.

      ## v1.1.1

      * Fixes A.

      ## v1.1.0

      * The version we had.
      """

      assert [{"1.2.0", newer}, {"1.1.1", older}] =
               LockChanges.cut_changelog(changelog, "1.1.0", "1.2.0")

      assert newer == "## v1.2.0 (2026-11-01)\n\n### Bug fixes\n\n* Fixes B."
      assert older == "## v1.1.1\n\n* Fixes A."
    end

    test "reads the heading styles packages use" do
      for heading <- [
            "## v2.0.0",
            "## 2.0.0",
            "## [v2.0.0](https://github.com/o/r/compare/v1.9.0...v2.0.0) (2026-12-01)",
            "## [2.0.0] — November 28th, 2026",
            "## v2.0.0 - 2026-05-30",
            "## Version v2.0.0",
            "### Version 2.0.0 (2018-01-28) ###",
            "# 2.0.0"
          ] do
        changelog = "#{heading}\n\nNew.\n\n#{String.replace(heading, "2.0.0", "1.0.0")}\n\nOld."

        assert [{"2.0.0", text}] = LockChanges.cut_changelog(changelog, "1.0.0", "2.0.0"),
               heading

        assert text == "#{heading}\n\nNew."
      end
    end

    test "keeps a smaller heading that names a version inside its section" do
      changelog = """
      ## v2.0.0

      ### 2.0 migration

      Rename `a` to `b`.

      ## v1.0.0

      First.
      """

      assert [{"2.0.0", text}] = LockChanges.cut_changelog(changelog, "1.0.0", "2.0.0")
      assert text =~ "Rename `a` to `b`."
    end

    test "leaves out an Unreleased section" do
      changelog =
        "## [Unreleased](https://github.com/o/r/compare/v2.0.0...HEAD)\n\nSoon.\n\n## 2.0.0\n\nNew."

      assert [{"2.0.0", "## 2.0.0\n\nNew."}] =
               LockChanges.cut_changelog(changelog, "1.0.0", "2.0.0")
    end

    test "is empty when the file has no version headings, or the versions are not versions" do
      assert LockChanges.cut_changelog("Just some text.\n\n- 1.2.0 was nice", "1.0.0", "2.0.0") ==
               []

      assert LockChanges.cut_changelog("## v2.0.0\n\nNew.", "0435d4ca364a", "2.0.0") == []
    end
  end

  describe "pick_releases/4" do
    @releases [
      %{"tag_name" => "@tanstack/react-query@5.108.4", "body" => "Fix D."},
      %{"tag_name" => "@tanstack/vue-query@5.108.4", "body" => "Another package."},
      %{"tag_name" => "@tanstack/react-query@5.108.3", "body" => ""},
      %{"tag_name" => "@tanstack/react-query@5.108.2", "body" => "Fix B.\n"},
      %{"tag_name" => "@tanstack/react-query@5.108.1", "body" => "The version we had."}
    ]

    test "takes this package's releases in the range, and skips the ones without notes" do
      assert {picked, true} =
               LockChanges.pick_releases(
                 @releases,
                 "@tanstack/react-query@",
                 "5.108.1",
                 "5.108.4"
               )

      assert picked == [
               {"5.108.4", "## @tanstack/react-query@5.108.4\n\nFix D."},
               {"5.108.2", "## @tanstack/react-query@5.108.2\n\nFix B."}
             ]
    end

    test "leaves out pre-releases, unless the new version is one" do
      releases = [
        %{"tag_name" => "v3.11.0", "body" => "The release."},
        %{"tag_name" => "v3.11.0-canary.1", "body" => "A canary."},
        %{"tag_name" => "v3.10.1", "body" => "The version we had."}
      ]

      assert {[{"3.11.0", _}], true} =
               LockChanges.pick_releases(releases, "v", "3.10.1", "3.11.0")

      assert {[{"3.11.0-canary.1", _}], true} =
               LockChanges.pick_releases(releases, "v", "3.10.1", "3.11.0-canary.1")
    end

    test "says to keep paging when the page has not reached the old version" do
      page = Enum.take(@releases, 2)

      assert {[{"5.108.4", _}], false} =
               LockChanges.pick_releases(page, "@tanstack/react-query@", "5.108.1", "5.108.4")
    end

    test "a bare or v prefix does not match another package's tag" do
      releases = [
        %{"tag_name" => "v2.0.0", "body" => "Ours."},
        %{"tag_name" => "vaul@2.0.0", "body" => "Not ours."},
        %{"tag_name" => "2.0.0-docs", "body" => "Not a release of ours."}
      ]

      assert {[{"2.0.0", "## v2.0.0\n\nOurs."}], false} =
               LockChanges.pick_releases(releases, "v", "1.0.0", "2.0.0")
    end
  end

  describe "commit_titles/1" do
    test "takes the first line of each commit message, in the order given" do
      compare = %{
        "total_commits" => 2,
        "commits" => [
          %{"commit" => %{"message" => "Limit alias expansion\n\nA long body.\nMore of it."}},
          %{"commit" => %{"message" => "  Bump version to 2.13.0  "}}
        ]
      }

      assert LockChanges.commit_titles(compare) == [
               "Limit alias expansion",
               "Bump version to 2.13.0"
             ]
    end

    test "is empty when the two tags hold the same commit" do
      assert LockChanges.commit_titles(%{"commits" => []}) == []
    end
  end

  test "notes_file_name/1 turns a scoped name into a file name" do
    assert LockChanges.notes_file_name("@tanstack/react-query") == "@tanstack__react-query.md"
    assert LockChanges.notes_file_name("ash") == "ash.md"
  end

  describe "no_notes/1" do
    @moved %{from: "1.0.0", to: "2.0.0", notes: :none}
    @release {:release, "https://github.com/o/r/releases/tag/v2.0.0", "o/r", "v2.0.0"}
    @page {:page, "https://hexdocs.pm/p/2.0.0/changelog.html"}

    test "names a package with no notes, whatever its changelog link is" do
      results = [
        Map.merge(@moved, %{name: "by-release", found: @release}),
        Map.merge(@moved, %{name: "by-page", found: @page}),
        Map.merge(@moved, %{name: "no-link", found: {:none, nil}})
      ]

      assert LockChanges.no_notes(results) == ["by-release", "by-page", "no-link"]
    end

    test "leaves out a package that has notes, or has none to collect" do
      notes = {"tmp/notes.md", ["2.0.0"]}
      commits = {:commits, "tmp/notes.md", "https://github.com/o/r/compare/v1.0.0...v2.0.0", 3}

      results = [
        Map.merge(@moved, %{name: "has-notes", found: @release, notes: notes}),
        Map.merge(@moved, %{name: "has-commits", found: {:none, nil}, notes: commits}),
        Map.merge(@moved, %{name: "@types/bun", found: {:types, nil}}),
        Map.merge(@moved, %{name: "gone", found: {:removed, nil}, to: nil}),
        Map.merge(@moved, %{name: "new", found: @page, from: nil})
      ]

      assert LockChanges.no_notes(results) == []
    end
  end

  describe "page?/2" do
    @url "https://hexdocs.pm/ash/3.39.1/changelog.html"

    setup do
      start_supervised!(%{id: :warnings, start: {LockChanges, :start_warnings, []}})
      :ok
    end

    test "a 200 is a page" do
      assert page_answers?(200)
      assert LockChanges.warnings() == []
    end

    test "a 404 is no page, and gives no warning" do
      refute page_answers?(404)
      assert LockChanges.warnings() == []
    end

    test "any other status is no page, with a warning that names the URL and the status" do
      refute page_answers?(429)
      refute page_answers?(503)

      assert [limited, down] = LockChanges.warnings()
      assert limited =~ "#{@url} answered 429"
      assert down =~ "#{@url} answered 503"
    end
  end

  defp page_answers?(status) do
    LockChanges.page?(@url, fn @url -> {:ok, status} end)
  end
end
