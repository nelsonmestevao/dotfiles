defmodule LockChanges do
  @moduledoc """
  The code behind `lock_changes.exs`, which says how to run it and what it prints.

  It lives in its own file so `lock_changes_test.exs` can load the module
  without running the script.
  """

  @warnings __MODULE__.Warnings

  def run(args) do
    {flags, rest} = Enum.split_with(args, &String.starts_with?(&1, "--"))
    all? = "--all" in flags
    base = List.first(rest) || merge_base()
    verify_ref!(base)

    {:ok, _} = start_warnings()

    if !gh_ready?() do
      warn(
        "`gh` is missing or not logged in (see `gh auth status`). GitHub releases can't be " <>
          "read, so packages that have release notes may show NO CHANGELOG FOUND."
      )
    end

    hex = hex_changes(base)
    npm = npm_changes(base)
    {listed, hidden} = Enum.split_with(npm, &(all? or &1.direct?))

    File.rm_rf!(notes_dir())
    File.mkdir_p!(notes_dir())

    IO.puts("Version changes since #{String.slice(base, 0, 12)}\n")

    results =
      (hex ++ listed)
      |> Task.async_stream(&look_up/1, max_concurrency: 16, timeout: 180_000)
      |> Enum.map(fn {:ok, change} -> change end)

    section("Hex packages (mix.lock)", Enum.filter(results, &(&1.manager == :hex)))
    section("npm packages (bun.lock)", Enum.filter(results, &(&1.manager == :npm)))

    if hidden != [] do
      IO.puts("#{length(hidden)} npm packages that no package.json names also changed.")
      IO.puts("Run again with --all to list them.\n")
    end

    IO.puts("TOTAL #{length(results)} packages listed")

    no_link = for %{found: {:none, _}, name: name} <- results, do: name
    no_notes = no_notes(results)

    if no_link != [] do
      IO.puts("NO CHANGELOG FOUND for #{length(no_link)}: #{Enum.join(no_link, ", ")}")
    end

    if no_notes != [] do
      IO.puts("NO NOTES COLLECTED for #{length(no_notes)}: #{Enum.join(no_notes, ", ")}")
    end

    Enum.each(warnings(), &IO.puts("WARNING #{&1}"))

    :ok
  end

  defp look_up(change) do
    found = find_changelog(change)

    change
    |> Map.put(:found, found)
    |> Map.put(:notes, collect_notes(change, found))
  end

  @doc """
  The names of the packages that moved from one version to another and got no
  notes file, whatever their changelog link is: a page, a GitHub release or
  none. A `@types` package and a removed one have no notes to collect.
  """
  def no_notes(results) do
    for %{notes: :none, found: found, from: from, to: to, name: name} <- results,
        elem(found, 0) not in [:types, :removed],
        from && to,
        do: name
  end

  @doc "Starts the list of warnings that `run/1` prints at the end."
  def start_warnings, do: Agent.start_link(fn -> [] end, name: @warnings)

  @doc "The warnings so far, oldest first, each one once."
  def warnings, do: @warnings |> Agent.get(& &1) |> Enum.reverse() |> Enum.uniq()

  defp warn(message), do: Agent.update(@warnings, &[message | &1])

  # -- what changed ----------------------------------------------------------

  defp hex_changes(base) do
    old_text = git_show(base, "mix.lock")
    old = hex_packages(old_text, "mix.lock at #{base}")
    new_text = File.read!("mix.lock")
    new = hex_packages(new_text, "mix.lock")
    direct = direct_hex()

    found =
      for {app, name, from, to} <- changes(old, new) do
        %{
          manager: :hex,
          name: name,
          app: app,
          from: from,
          to: to,
          direct?: app in direct,
          where: ["mix.lock"]
        }
      end

    warn_if_silent("mix.lock", old_text, new_text, found)
    found
  end

  # Loads mix.exs without compiling the app, which may not compile right after
  # an upgrade.
  defp direct_hex do
    Mix.start()
    Code.compile_file("mix.exs")
    MapSet.new(Mix.Project.config()[:deps] || [], &elem(&1, 0))
  end

  @doc """
  The packages of a `mix.lock`, as `%{app => {package name, version}}`. A git
  dependency's version is the start of its commit.
  """
  def hex_packages(text, label \\ "mix.lock")
  def hex_packages("", _label), do: %{}

  def hex_packages(text, label) do
    # Read like Mix does, so the quoted keys of mix.lock give no warnings.
    {lock, _} = text |> Code.string_to_quoted!(emit_warnings: false) |> Code.eval_quoted()

    if !is_map(lock) or lock == %{} do
      Mix.raise("Could not read any package from #{label}. Is it still a mix.lock?")
    end

    Map.new(lock, fn {app, entry} -> {app, {package_name(entry, app), lock_version(entry)}} end)
  end

  defp lock_version(entry) when elem(entry, 0) == :hex, do: elem(entry, 2)
  defp lock_version(entry) when elem(entry, 0) == :git, do: String.slice(elem(entry, 2), 0, 12)
  defp lock_version(entry), do: inspect(entry)

  defp package_name(entry, _app) when elem(entry, 0) == :hex, do: to_string(elem(entry, 1))
  defp package_name(_entry, app), do: to_string(app)

  # Outside the project, so the notes can't end up in a commit. The folder's
  # hash keeps two worktrees of the same name apart. It is /tmp by name, because
  # nix-shell sets TMPDIR to a new folder on every run.
  defp notes_dir do
    cwd = File.cwd!()

    Path.join([
      "/tmp",
      "project-upgrade-dependencies",
      "#{Path.basename(cwd)}-#{:erlang.phash2(cwd)}"
    ])
  end

  @doc "The folders with a `bun.lock` that git tracks."
  def npm_dirs do
    case System.cmd("git", ["ls-files", "--", "*bun.lock"], stderr_to_stdout: true) do
      {out, 0} ->
        for path <- String.split(out, "\n", trim: true),
            Path.basename(path) == "bun.lock",
            File.exists?(path),
            do: Path.dirname(path)

      {out, _} ->
        Mix.raise("`git ls-files` failed: #{String.trim(out)}")
    end
  end

  # One entry per package and version change, even when two folders share it.
  defp npm_changes(base) do
    npm_dirs()
    |> Enum.flat_map(&npm_changes(&1, base))
    |> Enum.group_by(&{&1.name, &1.from, &1.to})
    |> Enum.map(fn {_, [first | _] = same} ->
      %{
        first
        | where: Enum.map(same, &hd(&1.where)),
          direct?: Enum.any?(same, & &1.direct?)
      }
    end)
    |> Enum.sort_by(&{not &1.direct?, &1.name})
  end

  defp npm_changes(dir, base) do
    lock = Path.join(dir, "bun.lock")
    old_text = git_show(base, lock)
    new_text = File.read!(lock)
    old = bun_packages(old_text, "#{lock} at #{base}")
    new = bun_packages(new_text, lock)
    direct = direct_npm(dir)

    found =
      for {key, name, from, to} <- changes(old, new) do
        %{
          manager: :npm,
          name: name,
          dir: dir,
          from: from,
          to: to,
          direct?: key in direct,
          where: [lock]
        }
      end

    warn_if_silent(lock, old_text, new_text, found)
    found
  end

  @doc """
  The packages of a `bun.lock`, as `%{key => {package name, version}}`.

  bun.lock is JSON with trailing commas, so this reads the one line each
  package has:

      "lucide-react": ["lucide-react@1.84.0", "", {...}, "sha512-..."],

  The key is the package's name, or `parent/name` for a second copy that only
  `parent` uses. It raises when a lock file that has text gives no package:
  that means bun changed the format, and every count would be wrong.
  """
  def bun_packages(text, label \\ "bun.lock")
  def bun_packages("", _label), do: %{}

  def bun_packages(text, label) do
    packages =
      ~r/^    "([^"]+)": \["((?:@[^"\/]+\/)?[^"@]+)@([^"]+)"/m
      |> Regex.scan(text)
      |> Map.new(fn [_, key, name, version] -> {key, {name, version}} end)

    if packages == %{} do
      Mix.raise(
        "Could not read any package from #{label}. " <>
          "Has bun changed the lock file format? Fix bun_packages/2 in #{__ENV__.file}."
      )
    end

    packages
  end

  @doc """
  The entries that differ between two package maps, as
  `{key, name, from, to}`. `from` is nil for a new package, `to` for a removed one.
  """
  def changes(old, new) do
    for key <- old |> Map.merge(new) |> Map.keys() |> Enum.sort(),
        {_, from} = old[key] || {nil, nil},
        {_, to} = new[key] || {nil, nil},
        from != to do
      {name, _} = new[key] || old[key]
      {key, name, from, to}
    end
  end

  defp direct_npm(dir) do
    json = dir |> Path.join("package.json") |> File.read!() |> JSON.decode!()

    ~w(dependencies devDependencies)
    |> Enum.flat_map(&Map.keys(json[&1] || %{}))
    |> MapSet.new()
  end

  # A lock file can change with no version moving (a new hash, say). Say so,
  # because it can also mean this script no longer reads the file right.
  defp warn_if_silent(path, old_text, new_text, found) do
    if old_text != "" and old_text != new_text and found == [] do
      warn(
        "#{path} differs from the base, but no version in it changed. Check `git diff #{path}`."
      )
    end
  end

  # -- where the changelog is ------------------------------------------------

  defp find_changelog(%{to: nil}), do: {:removed, nil}

  defp find_changelog(%{manager: :npm, name: "@types/" <> _}), do: {:types, nil}

  defp find_changelog(%{manager: :hex} = change) do
    repo = hex_repo(change.app)
    to = change.to

    candidates =
      [{:page, "https://hexdocs.pm/#{change.name}/#{to}/changelog.html"}] ++
        if repo do
          [
            {:release, repo, "v#{to}"},
            {:release, repo, to},
            {:page, "#{repo}/blob/v#{to}/CHANGELOG.md"},
            {:page, "#{repo}/blob/#{to}/CHANGELOG.md"},
            {:page, "#{repo}/blob/HEAD/CHANGELOG.md"}
          ]
        else
          []
        end

    first_working(candidates, repo)
  end

  defp find_changelog(%{manager: :npm} = change) do
    {repo, subdir} = npm_repo(change)
    tags = Enum.map(tag_prefixes(change), &(&1 <> change.to))

    candidates =
      if repo do
        Enum.map(tags, &{:release, repo, &1}) ++
          Enum.map(tags ++ ["HEAD"], &{:page, "#{repo}/blob/#{&1}/#{subdir}CHANGELOG.md"})
      else
        []
      end

    first_working(candidates, repo)
  end

  # What a repository may write before the version in a tag: v1.2.3, 1.2.3,
  # @tanstack/react-query@1.2.3, react-query@1.2.3 or react-query-v1.2.3.
  defp tag_prefixes(%{manager: :hex}), do: ["v", ""]

  defp tag_prefixes(%{manager: :npm, name: name}) do
    short = name |> String.split("/") |> List.last()
    Enum.uniq(["v", "#{name}@", "", "#{short}@", "#{short}-v"])
  end

  defp first_working(candidates, repo) do
    Enum.find_value(candidates, {:none, repo}, fn
      {:page, url} -> if page?(url), do: {:page, url}
      {:release, repo, tag} -> release(repo, tag)
    end)
  end

  @doc """
  Whether `url` answers 200. A 404 is an answer too: there is no such page.
  Any other status gets a warning, because the page may be there. Without it,
  a rate limit (429) or a server error would read as NO CHANGELOG FOUND.

  `status` asks for the page's status, so a test can answer in its place.
  """
  def page?(url, status \\ &http_status/1) do
    case status.(url) do
      {:ok, 200} ->
        true

      {:ok, 404} ->
        false

      {:ok, status} ->
        warn("#{url} answered #{status}, so the page may be there. Run this again later.")
        false

      {:error, message} ->
        warn("Could not reach #{URI.parse(url).host}: #{message}")
        false
    end
  end

  # The status a URL answers with, after any redirect.
  defp http_status(url) do
    case curl(["--head", "--output", "/dev/null", "--write-out", "%{http_code}", url]) do
      {out, 0} -> {:ok, String.to_integer(out)}
      # curl still writes the status, 000, after its error.
      {out, _} -> {:error, out |> String.trim_trailing("000") |> String.trim()}
    end
  end

  # `--disable` must come first. It skips ~/.curlrc, which could change the output.
  defp curl(args) do
    options = ~w(--disable --silent --show-error --location --globoff --compressed
                 --connect-timeout 15 --max-time 30)

    System.cmd("curl", options ++ args, stderr_to_stdout: true)
  end

  # A release counts only when it has notes.
  defp release(repo, tag) do
    "https://github.com/" <> slug = repo

    case gh_api("repos/#{slug}/releases/tags/#{tag}") do
      {:ok, %{"body" => body}} when is_binary(body) and body != "" ->
        {:release, "#{repo}/releases/tag/#{tag}", slug, tag}

      _ ->
        nil
    end
  end

  defp gh_ready? do
    case System.find_executable("gh") do
      nil -> false
      gh -> match?({_, 0}, System.cmd(gh, ["auth", "status"], stderr_to_stdout: true))
    end
  end

  # A 404 is an answer: there is no such release. Anything else is a failure
  # worth a warning, such as a rate limit.
  defp gh_api(path) do
    with gh when is_binary(gh) <- System.find_executable("gh"),
         {out, 0} <- System.cmd(gh, ["api", path], stderr_to_stdout: true),
         {:ok, json} <- JSON.decode(out) do
      {:ok, json}
    else
      {out, _status} when is_binary(out) ->
        if !(out =~ "HTTP 404") do
          warn("`gh api #{path}` failed: #{out |> String.trim() |> String.slice(0, 200)}")
        end

        :error

      _ ->
        :error
    end
  end

  defp hex_repo(app) do
    with {:ok, terms} <- :file.consult(~c"deps/#{app}/hex_metadata.config"),
         {_, links} <- List.keyfind(terms, "links", 0) do
      links
      |> Enum.map(fn
        {_, url} -> url
        [_, url] -> url
      end)
      |> Enum.find_value(&github/1)
    else
      _ -> nil
    end
  end

  defp npm_repo(%{dir: dir, name: name}) do
    with {:ok, text} <- File.read(Path.join([dir, "node_modules", name, "package.json"])),
         {:ok, json} <- JSON.decode(text) do
      case json["repository"] do
        %{"url" => url} = repo -> {github(url), subdir(repo["directory"])}
        url when is_binary(url) -> {github(url), ""}
        _ -> {nil, ""}
      end
    else
      _ -> {nil, ""}
    end
  end

  defp subdir(nil), do: ""
  defp subdir(dir), do: String.trim(dir, "/") <> "/"

  @doc """
  The `https://github.com/owner/repo` address for any of the ways packages
  write it, or nil when the address is not on GitHub:

      https://github.com/o/r        git+https://github.com/o/r.git
      git://github.com/o/r.git      git@github.com:o/r.git
      github:o/r                    o/r
  """
  def github(url) do
    cond do
      match = Regex.run(~r{github\.com[/:]([\w.-]+)/([\w.-]+?)(?:\.git)?(?:[/#?].*)?$}, url) ->
        [_, owner, repo] = match
        "https://github.com/#{owner}/#{repo}"

      match = Regex.run(~r{^(?:github:)?([\w.-]+)/([\w.-]+)$}, url) ->
        [_, owner, repo] = match
        "https://github.com/#{owner}/#{repo}"

      true ->
        nil
    end
  end

  # -- the notes of every version in between ---------------------------------

  # Writes one file per package with the notes of each version after `from`,
  # up to `to`. Tries the changelog file on disk, then the GitHub releases, then
  # the CHANGELOG.md the link points to, then the one on the default branch.
  defp collect_notes(%{from: from, to: to} = change, found) do
    sources = [
      fn -> from_local_file(change) end,
      fn -> from_releases(change, found) end,
      fn -> from_linked_file(change, found) end,
      fn -> from_repo_file(change) end
    ]

    with {:ok, _} <- parse_version(from),
         {:ok, to} <- parse_version(to) do
      path = Path.join(notes_dir(), notes_file_name(change.name))

      case best_source(sources, to_string(to)) || from_commits(change, found) do
        {:commits, url, titles, total} ->
          File.write!(path, commits_file(change, url, titles, total))
          {:commits, path, url, total}

        {source, sections} ->
          File.write!(path, notes_file(change, found, source, sections))
          {path, Enum.map(sections, &elem(&1, 0))}

        nil ->
          :none
      end
    else
      _ -> :none
    end
  end

  # The first source that has the new version wins. A changelog file on disk
  # can lag behind the release, and then a later source has more. If none has
  # the new version, the first that has anything is better than nothing.
  defp best_source(sources, to) do
    Enum.reduce_while(sources, nil, fn source, partial ->
      case source.() do
        {_, [_ | _] = sections} = result ->
          if Enum.any?(sections, &(elem(&1, 0) == to)),
            do: {:halt, result},
            else: {:cont, partial || result}

        _ ->
          {:cont, partial}
      end
    end)
  end

  defp from_local_file(change) do
    with path when is_binary(path) <- local_changelog(change),
         [_ | _] = sections <- cut_changelog(File.read!(path), change.from, change.to) do
      {path, sections}
    else
      _ -> nil
    end
  end

  defp from_releases(change, {:release, _url, slug, tag}) do
    prefix = String.replace_suffix(tag, change.to, "")

    sections =
      Enum.reduce_while(1..5, [], fn page, acc ->
        case gh_api("repos/#{slug}/releases?per_page=100&page=#{page}") do
          {:ok, releases} when is_list(releases) ->
            {picked, done?} = pick_releases(releases, prefix, change.from, change.to)
            acc = acc ++ picked
            if done? or length(releases) < 100, do: {:halt, acc}, else: {:cont, acc}

          _ ->
            {:halt, acc}
        end
      end)

    if sections != [], do: {"GitHub releases of #{slug}", sections}
  end

  defp from_releases(_change, _found), do: nil

  defp from_linked_file(change, {:page, "https://github.com/" <> rest = url}) do
    raw =
      "https://raw.githubusercontent.com/" <> String.replace(rest, "/blob/", "/", global: false)

    with {body, 0} <- curl(["--fail", raw]),
         [_ | _] = sections <- cut_changelog(body, change.from, change.to) do
      {url, sections}
    else
      _ -> nil
    end
  end

  defp from_linked_file(_change, _found), do: nil

  # The last try: CHANGELOG.md on the repository's default branch. It helps
  # when the link is a HexDocs page and the package does not ship the file.
  defp from_repo_file(change) do
    {repo, subdir} =
      case change do
        %{manager: :hex, app: app} -> {hex_repo(app), ""}
        %{manager: :npm} -> npm_repo(change)
      end

    if repo, do: from_linked_file(change, {:page, "#{repo}/blob/HEAD/#{subdir}CHANGELOG.md"})
  end

  @doc """
  The sections of a changelog for the versions after `from`, up to and
  including `to`, as `[{version, text}]` in the file's order.

  A section starts at a heading that names a version, in any of the styles
  packages use: `## v1.2.3`, `## [v1.2.3](url) (date)`, `## 1.2.3 - date`,
  `## [1.2.3] — date`, `## Version 1.2.3`. It runs to the next such heading of
  the same level. Returns `[]` when the file has no such headings or `from` and
  `to` are not versions, so the caller can try another source.
  """
  def cut_changelog(text, from, to) do
    with {:ok, from} <- parse_version(from),
         {:ok, to} <- parse_version(to) do
      text
      |> String.split("\n")
      |> sections()
      |> Enum.filter(fn {version, _} -> in_range?(version, from, to) end)
      |> Enum.map(fn {version, lines} ->
        {to_string(version), lines |> Enum.join("\n") |> String.trim()}
      end)
    else
      _ -> []
    end
  end

  @heading ~r/^(\#{1,4})\s+(?:[A-Za-z@\/._-]+\s+)?\[?v?(\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z.]+)?)\]?/

  # Only headings of the first version heading's level start a section, so a
  # "### 2.0 migration" inside "## v2.0.0" stays inside it.
  defp sections(lines) do
    {done, current, _level} =
      Enum.reduce(lines, {[], nil, nil}, fn line, {done, current, level} ->
        case version_heading(line) do
          {heading_level, version} when level in [nil, heading_level] ->
            {close(done, current), {version, [line]}, heading_level}

          _ ->
            {done, add_line(current, line), level}
        end
      end)

    done |> close(current) |> Enum.reverse()
  end

  defp version_heading(line) do
    with [_, hashes, text] <- Regex.run(@heading, line),
         {:ok, version} <- parse_version(text) do
      {String.length(hashes), version}
    else
      _ -> nil
    end
  end

  defp add_line(nil, _line), do: nil
  defp add_line({version, lines}, line), do: {version, [line | lines]}

  defp close(done, nil), do: done
  defp close(done, {version, lines}), do: [{version, Enum.reverse(lines)} | done]

  # After `from`, up to and including `to`. A pre-release (3.11.0-canary.4)
  # counts only when the new version is one too: otherwise its changes are in
  # the notes of the release that followed it.
  defp in_range?(version, from, to) do
    Version.compare(version, from) == :gt and Version.compare(version, to) != :gt and
      (version.pre == [] or to.pre != [])
  end

  defp parse_version(text) when is_binary(text) do
    text = if text =~ ~r/^\d+\.\d+$/, do: text <> ".0", else: text
    Version.parse(text)
  end

  defp parse_version(_), do: :error

  # For a package with no changelog anywhere: the commits between the tags of
  # the two versions. Their titles are not notes, but they say where to look.
  defp from_commits(change, {:none, "https://github.com/" <> slug = repo}) do
    Enum.find_value(tag_prefixes(change), fn prefix ->
      range = "#{prefix}#{change.from}...#{prefix}#{change.to}"

      case gh_api("repos/#{slug}/compare/#{range}") do
        {:ok, %{"commits" => [_ | _]} = compare} ->
          titles = commit_titles(compare)

          {:commits, "#{repo}/compare/#{range}", titles,
           compare["total_commits"] || length(titles)}

        _ ->
          nil
      end
    end)
  end

  defp from_commits(_change, _found), do: nil

  @doc """
  The first line of each commit message in an answer of GitHub's compare API,
  oldest first, as the API gives them.
  """
  def commit_titles(%{"commits" => commits}) do
    for %{"commit" => %{"message" => message}} <- commits do
      message |> String.split("\n", parts: 2) |> hd() |> String.trim()
    end
  end

  @doc """
  From one page of a repository's releases (newest first, as GitHub's API gives
  them), the ones for this package after `from`, up to and including `to`, as
  `[{version, notes}]`. `prefix` is what the package's tags have before the
  version: `"v"`, `""` or `"@tanstack/react-query@"`.

  The second element is true once the page has reached `from`, so the caller
  can stop asking for older pages.
  """
  def pick_releases(releases, prefix, from, to) do
    {:ok, from} = parse_version(from)
    {:ok, to} = parse_version(to)

    ours =
      for %{"tag_name" => tag} = release <- releases,
          String.starts_with?(tag, prefix),
          {:ok, version} <- [tag |> String.replace_prefix(prefix, "") |> parse_version()] do
        {version, tag, release["body"] || ""}
      end

    picked =
      for {version, tag, body} <- ours,
          in_range?(version, from, to),
          String.trim(body) != "" do
        {to_string(version), "## #{tag}\n\n#{String.trim(body)}"}
      end

    {picked, Enum.any?(ours, fn {version, _, _} -> Version.compare(version, from) != :gt end)}
  end

  @doc "The notes file for a package: a scoped name has a slash, which a file name can't."
  def notes_file_name(package), do: String.replace(package, "/", "__") <> ".md"

  defp notes_file(change, found, source, sections) do
    link =
      case found do
        {:page, url} -> url
        {:release, url, _, _} -> url
        _ -> "none found"
      end

    """
    # #{change.name} #{change.from} => #{change.to}

    Changelog: #{link}
    Source: #{source}
    Versions: #{Enum.map_join(sections, ", ", &elem(&1, 0))}

    #{Enum.map_join(sections, "\n\n", &elem(&1, 1))}
    """
  end

  defp commits_file(change, url, titles, total) do
    cut =
      if total > length(titles), do: "\nGitHub lists the first #{length(titles)} of #{total}.\n"

    """
    # #{change.name} #{change.from} => #{change.to}

    Changelog: none found
    Source: the #{total} commits between the tags of the two versions
    #{url}
    #{cut}
    These are commit titles, oldest first, not release notes. Read the code diff
    for each one that could reach the app.

    #{Enum.map_join(titles, "\n", &"- #{&1}")}
    """
  end

  # -- output ----------------------------------------------------------------

  defp section(_title, []), do: :ok

  defp section(title, changes) do
    IO.puts("#{title}: #{length(changes)} changed\n")
    Enum.each(changes, &print/1)
  end

  defp print(change) do
    kind = if change.direct?, do: "direct", else: "transitive"
    IO.puts("#{change.name} #{change.from || "new"} => #{change.to || "removed"} (#{kind})")

    if change.manager == :npm and change.to do
      IO.puts("  in:        #{Enum.join(change.where, ", ")}")
    end

    case change.found do
      {:page, url} ->
        # HEAD is the default branch: the whole file, with no tag to pin it to.
        note = if url =~ "/blob/HEAD/", do: " (the file as it is today, find #{change.to} in it)"
        IO.puts("  changelog: #{url}#{note}")

      {:release, url, _slug, _tag} ->
        IO.puts("  changelog: #{url}")

      {:types, _} ->
        IO.puts("  changelog: none, the package only holds types")

      {:removed, _} ->
        IO.puts("  changelog: none, the package is gone")

      {:none, repo} ->
        IO.puts("  changelog: NO CHANGELOG FOUND")
        if repo, do: IO.puts("  repo:      #{repo}")

        if change.manager == :hex and change.from do
          IO.puts(
            "  code diff: https://diff.hex.pm/diff/#{change.name}/#{change.from}..#{change.to}"
          )
        end
    end

    print_notes(change)
    IO.puts("")
  end

  defp print_notes(%{notes: {path, versions}}) do
    count = length(versions)

    IO.puts(
      "  notes:     #{path} (#{count} #{if count == 1, do: "version", else: "versions"}: #{Enum.join(versions, ", ")})"
    )
  end

  defp print_notes(%{notes: {:commits, path, url, total}}) do
    IO.puts("  commits:   #{url}")
    IO.puts("  notes:     #{path} (the titles of #{total} commits, not release notes)")
  end

  defp print_notes(%{found: {kind, _}}) when kind in [:types, :removed], do: :ok
  defp print_notes(%{from: nil}), do: IO.puts("  notes:     none, the package is new here")

  defp print_notes(change) do
    where =
      case {local_changelog(change), change.found} do
        {path, _} when is_binary(path) -> "read #{path}"
        {_, {:page, _url}} -> "read the changelog link"
        {_, {:release, _, slug, tag}} -> "run gh release view '#{tag}' --repo #{slug}"
        _ -> "look in the repository"
      end

    IO.puts("  notes:     NONE COLLECTED, #{where}")
  end

  defp local_changelog(%{manager: :hex, app: app}), do: existing("deps/#{app}/CHANGELOG.md")

  defp local_changelog(%{manager: :npm, dir: dir, name: name}),
    do: existing(Path.join([dir, "node_modules", name, "CHANGELOG.md"]))

  defp existing(path), do: if(File.exists?(path), do: path)

  # -- git -------------------------------------------------------------------

  defp merge_base do
    case System.cmd("git", ["merge-base", "origin/HEAD", "HEAD"], stderr_to_stdout: true) do
      {out, 0} ->
        String.trim(out)

      {out, _} ->
        Mix.raise(
          "`git merge-base origin/HEAD HEAD` failed: #{String.trim(out)}\n" <>
            "Run `git remote set-head origin --auto`, or give a base ref as the first argument."
        )
    end
  end

  # Without this, a base that does not exist would read as "every package is new".
  defp verify_ref!(base) do
    case System.cmd("git", ["rev-parse", "--verify", "--quiet", "#{base}^{commit}"],
           stderr_to_stdout: true
         ) do
      {_, 0} -> :ok
      _ -> Mix.raise("`#{base}` is not a commit git knows. Give a branch, tag or commit.")
    end
  end

  # A file the base does not have reads as empty.
  defp git_show(base, path) do
    case System.cmd("git", ["show", "#{base}:#{path}"], stderr_to_stdout: true) do
      {out, 0} -> out
      _ -> ""
    end
  end
end
