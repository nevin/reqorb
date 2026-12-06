# reqorb

A fast, native API client for HTTP, GraphQL, WebSocket and gRPC: a desktop app, an iPad app and a
command-line tool on a shared Rust core.

reqorb is an API client in the spirit of Postman, built as a native app rather than a web
view. One Rust core does the networking and powers all three front ends.

## Features

- **HTTP:** six body types (form-data, url-encoded, raw, binary, GraphQL, none), 12
  authorization types, cookies, redirects and per-request settings.
- **Streaming:** a response is shown as it arrives, Server-Sent Events are listed one
  by one, and a send can be stopped part way, keeping what came.
- **GraphQL:** a query and variables editor, the server's schema to browse and write
  queries from, the errors a `200` response hides, and subscriptions over WebSocket
  or Server-Sent Events.
- **Tabs:** several requests open at once, each keeping its own edits and response.
- **Find anything:** `⌘K` finds a saved request, an open tab, an environment or an
  action by a few letters of its name.
- **Menus and shortcuts:** a full menu bar on the Mac, right-click menus on tabs,
  requests and collections, and every shortcut listed under `⌘/`.
- **Large files:** **Open file…** opens a file of any size, up to a gigabyte or so, at
  once, to read, search, edit and save; responses and specs over a megabyte open the
  same way.
- **Code editor:** bodies, GraphQL queries, messages, tests, variables and responses are
  coloured by language, with line numbers, bracket matching, find and replace, folding of
  responses, and completion of `{{variables}}` and GraphQL fields.
- **WebSocket:** connect, send messages and watch a timestamped log that can be
  filtered, saved as HAR and opened in the HAR analyser.
- **gRPC:** load methods by server reflection or from a `.proto` file and call them with
  JSON messages, including streaming methods, whose responses are shown as they arrive.
- **Tests and chaining:** check each response with one-line tests, and capture values
  from it to use in later requests.
- **Scripts:** JavaScript before a request, to prepare it, and on its response, to test
  it; scripts written for Postman with `pm.*` run as they are.
- **Collections and environments:** `{{variables}}`, folders and standalone requests.
- **Collections as files:** keep a collection in a folder, one file for each request,
  to put under version control and share; credentials stay out of the files.
- **Runner:** run a collection or a folder and see how each request came out, once or
  once for each row of a CSV or JSON data file.
- **Import:** Postman, OpenAPI / Swagger (file or URL), HAR, curl and `.env`.
- **Export:** Postman, Bruno, curl, `.env`, and the session as a HAR file.
- **Code generation:** any request as code to copy or save: curl, JavaScript,
  TypeScript, Python, Go, Rust, Java, Kotlin, Swift, C++, C#, PHP, Ruby, Dart or
  PowerShell.
- **HAR analysis:** totals, a timeline and findings (failures, slow or oversized
  responses, credentials in URLs) for any HAR file or the current session.
- **History:** every request sent is kept with its response, searchable, and opens
  again as it was written.
- **Credentials at rest:** saved passwords, tokens and cookies are encrypted with a key
  kept in the system keychain.
- **Redaction:** one checkbox on any export replaces tokens, passwords, cookies and
  keys with `[REDACTED]`.
- **CLI:** send requests, run whole collections, and convert between formats.

## Status

Built and tested on macOS and the iPad simulator. Windows and Linux are targets, but the
app has not been built on either yet.

## Requirements

- Rust 1.99 or later
- Flutter 3.50 or later, for the app
- Xcode, for the macOS and iPad builds
- `cargo install flutter_rust_bridge_codegen`, only if you change the bridge in
  `app/rust/src/api`

## Getting started

Run the desktop app:

```bash
cd app && flutter run -d macos
```

Run it on an iPad simulator:

```bash
cd app && flutter run -d "iPad Pro 11-inch (M4)"
```

Build and try the CLI:

```bash
cargo run -p reqorb-cli -- GET httpbin.org/get -i
```

Install the CLI as `reqorb`:

```bash
cargo install --path crates/reqorb-cli
```

## CLI examples

```bash
reqorb GET httpbin.org/get -i
reqorb GET '{{base}}/get' -e dev.env --var base=https://httpbin.org
reqorb POST https://httpbin.org/post --json '{"n": 1}'
reqorb GET httpbin.org/get --test 'status == 200' --test 'body.url exists'
reqorb GET httpbin.org/get --post-script "test('ok', () => expect(response.status).toBe(200))"
reqorb GET httpbin.org/get --har session.har             # save the exchanges as HAR
reqorb GET httpbin.org/get --har session.har --redact    # the same, without credentials

reqorb POST https://countries.trevorblades.com/graphql \
  --graphql 'query ($code: ID!) { country(code: $code) { name } }' --variables '{"code": "IN"}'
reqorb POST https://countries.trevorblades.com/graphql --schema   # the server's schema

reqorb import shop.postman_collection.json -o shop.reqorb.json
reqorb import https://petstore.swagger.io/v2/swagger.json -o petstore.reqorb.json
reqorb run shop.reqorb.json -e dev.env                   # or one request by name
reqorb run shop.reqorb.json --data users.csv --bail      # once per row, stop at a failure
reqorb export shop.reqorb.json -f folder -o shop/        # one file per request, for git
reqorb run shop/                                         # a folder runs like a file
reqorb export shop.reqorb.json -f bruno                  # reqorb | postman | bruno | curl | dotenv
reqorb export shop.reqorb.json -f postman --redact       # safe to share
reqorb import session.har -o session.reqorb.json         # a HAR from reqorb or a browser
reqorb analyze session.har                               # totals, slowest requests and findings

reqorb POST https://httpbin.org/post --json '{"n": 1}' --code python   # print code, send nothing
reqorb code shop.reqorb.json 'Orders/Create' -l go -e dev.env -o create.go

reqorb ws wss://echo.websocket.org -m hello -n 2
reqorb ws wss://echo.websocket.org -m hello -n 2 --har chat.har   # keep the conversation
reqorb analyze chat.har --messages                       # and read it back
reqorb grpc grpcb.in:9000                                # list methods
reqorb grpc grpcb.in:9000 hello.HelloService/SayHello -d '{"greeting":"hi"}'
```

`reqorb --help` and `reqorb <command> --help` list every option.

### Exit codes

Every command exits with one of three codes, so a script or CI job can tell a failing
API from a broken command:

| Code | Means |
|---|---|
| `0` | Everything passed |
| `1` | It ran, but something it checked failed: see below |
| `2` | It could not run: a wrong option, a file that cannot be read or parsed, a request that could not be sent |

What counts as failing, for `1`:

- **A request** (`reqorb GET …`, or `run` with one request): if it has tests, any test
  failing; if it has none, a status of 400 or more, or GraphQL errors in the response.
- **`run`** with several requests: any of them failing as above, or failing to send.
  `--bail` stops at the first.
- **`grpc`**: a status other than `OK`.
- **`ws`**: an error on the connection.

`import`, `export`, `code` and `analyze` exit with `0` or `2`.

## Variables and formats

`{{name}}` is substituted in the URL, headers and body. Priority is `--var`, then the
environment, then the collection's own variables.

| Format | Import | Export |
| --- | --- | --- |
| reqorb JSON | collections, environments | collections, environments |
| Postman v2.0/v2.1 | collections, environments | collections (v2.1), environments |
| OpenAPI 3.x / Swagger 2.0 (JSON or YAML, file or URL) | collection | – |
| Bruno (collection JSON) | – | collections |
| HAR 1.2 | collection, one request per entry | the session's exchanges |
| curl | one command | one command per request |
| `.env` | environment | environment |

## Settings

The app's Settings (bottom of the sidebar, or `⌘,` on a Mac) apply to every request and are saved with the
workspace.

| Setting | What it does |
| --- | --- |
| Working directory | The folder holding the files requests send; see below |
| HTTP version | Auto, HTTP/1 or HTTP/2 |
| Request timeout | Seconds to wait for a response; 0 waits as long as it takes |
| Max response size | A larger response is abandoned part way; 0 means any size |
| SSL certificate verification | Refuse servers whose certificate cannot be verified |
| Automatically follow redirects | When off, a redirect is shown as the response |
| Send no-cache header | Adds `Cache-Control: no-cache` unless the request sets its own |
| Ask before discarding unsaved changes | When off, opening another request drops the edits |
| Layout | Response beside the request, below it, or decided by the window's width |
| Font size, indentation | For URLs, headers and bodies; and for formatted JSON |
| Proxy | The system's, none, or an `http://`, `https://` or `socks5://` address |

SSL verification and redirects are defaults: a request that changes anything on its own
Settings tab keeps its own choices. The proxy applies to HTTP requests only. The CLI has
the same controls as flags: `-k`, `--no-follow`, `--max-size MB`, `-x/--proxy URL`,
`--no-proxy`, `--working-dir DIR` and `--allow-outside`.

### History

Every HTTP request you send is recorded with its response and kept between launches.
**History** in the sidebar lists them newest first, grouped by day; search by address,
method, status or name, or turn on **Bodies** to search headers and bodies as well, with
a line from each match shown under it ("which response had this ID?"). Opening one puts the request back in the editor as it was
written, `{{variables}}` and authorization included, beside the response it got, without
sending anything. The same view can analyse the whole history as a HAR report, or clear
it.

- **How much:** the last 500 requests by default; **Settings › General › History**
  changes that, and 0 keeps none and forgets what was kept.
- **What is kept:** redirects and authorization round trips are recorded as well as the
  final answer. Bodies over 512 KB are cut short and binary bodies are left out.
- **Privacy:** responses hold as much that is private as requests do, so with
  **Encrypt saved credentials** on, each entry is encrypted whole. The file,
  `history.jsonl`, sits beside the workspace file.
- WebSocket and gRPC calls are not recorded yet.

### Comparing responses

The compare button over a response (or **Request › Compare Response…**, or the `⌘K`
box) compares it with the previous response in the same tab, the response in another
tab, or one picked from the history. In the history, right-click a request (or hold it
on iPad) to compare it with the send of the same request before it, or choose
**Compare with…** and then a second request. The earlier response goes on the left.

- **Changes:** when both bodies are JSON, every value that differs, with its path written
  as tests and captures write it (`body.items[2].price`), ready to copy. Keys in another
  order, other indenting and `1` against `1.0` do not count. Elements of an array that all
  carry an `id` (or `_id`, `uuid`, `key`) are matched by it, so an inserted element shows
  as one addition rather than every element after it changing.
- **Body:** both bodies line by line, with unchanged runs folded away. JSON is indented
  with its keys sorted, so it lines up.
- **Headers:** those that differ, by name whatever their case. Dates, request ids and
  other headers that change on every response are hidden until asked for.

The first 1,000 differing values are listed. A body the history kept only in part, or a
response too large to hold in memory, is compared as far as it was kept; binary bodies
are only said to be the same or not.

### Saved credentials

The workspace is a readable JSON file, so reqorb encrypts the credentials in it before
saving: passwords, tokens and keys on the Auth tab, headers such as `Authorization` and
`X-Api-Key`, every cookie's value, a proxy address with a password in it, and
environment or collection variables that are named like a credential (`token`,
`password`, `api_key`, …) or marked with the word `secret`:

```text
base_url=https://api.example.com
secret session=abc123
```

The key is made on first use and kept in the system keychain, never in the file, so a
copied or backed-up workspace gives nothing away. Everything else in the file stays
readable, and an unchanged workspace saves to an unchanged file.

- **Another machine:** opened without its key, a workspace loads in full except for the
  encrypted values, which stay locked. Settings says how many; a request that uses one
  is stopped before it is sent, and saving does not destroy them.
- **Switching it off:** **Settings › General › Security › Encrypt saved credentials**.
  The next save writes everything as plain text.
- **Where it works:** the Keychain on macOS and iPad, the Credential Manager on
  Windows, and the Secret Service (GNOME Keyring or KWallet) on Linux. Where none is
  running, Settings says so, and credentials are saved as plain text.
- **What it does not cover:** credentials typed into a URL or a request body, and files
  you export; use **Redact** for those.
- **The file itself** is readable by your user only, and is written whole or not at
  all. One that cannot be read is kept beside it under a dated name, rather than
  replaced by the new, empty workspace.

[SECURITY.md](SECURITY.md) sets out what reqorb protects and how to report a problem.

### Working directory

Requests can send files: a binary body, or a file field in a form. Choose a working
directory (first in Settings › General) to keep those files in one folder:

- File paths are looked up in it, and a file picked from inside it is saved as a
  relative path, so a shared collection works on any machine that has the folder.
- Requests may read files only from that folder. A path that leads out of it, by an
  absolute path, `..` or a link, stops the request before it is sent. This matters
  for collections from someone else, which could otherwise send any file reqorb can
  read. **Allow reading files outside working directory** turns the limit off.
- Choosing the folder is how the system is asked for permission to use it. On macOS,
  where the app is sandboxed, that permission is kept for the next launch. Settings
  shows whether reqorb can read and write the folder, and offers **Give access** when
  it cannot.

Without a working directory, requests read files from wherever their paths point.

## Tests and chaining

A request can carry tests and captures, written one per line in the **Tests** tab or
in the request's `tests` and `captures` lists in a reqorb file.

```text
status == 200
time < 500
header content-type contains json
body.items[0].name == Widget
body.user.email exists
```

A test reads `status`, `time` (ms), `size` (bytes), `header NAME`, `body`, or a field
of a JSON body such as `body.user.id` or `body.items[0]`, and compares it with `==`,
`!=`, `<`, `<=`, `>`, `>=`, `contains`, `exists` or `missing`. Values compare as numbers
when both sides are numbers, and may use `{{variables}}`.

```text
token = body.access_token
requestId = header x-request-id
```

A capture keeps a value from the response as a variable. Captured variables take
priority over the environment and the collection: in the app they last until the
session is cleared or the app quits, and in `reqorb run` they pass from each request
to the ones after it, which is how a login request hands its token on.

`reqorb run` prints each test under its request and exits with 1 if any failed. A
request with tests passes or fails by them alone, so `status == 404` can be a pass.
Tests and captures are kept in reqorb's own format; Postman, Bruno and curl exports
leave them out. For anything they cannot express there are [scripts](#scripts).

## Keeping a collection in a folder

A collection can be kept as a folder of files, so that a change to one request is a
change to one file and two people's changes merge as files do.

```text
shop/
  collection.json              the name, the variables and the order of things
  Login.request.json           a request, under the name it goes by
  Orders/
    folder.json                the folder's name and order
    List orders.request.json
```

- **Keep in a folder…** in a collection's menu asks for a folder and writes the
  collection there. From then on every change is written as it is made, touching only
  the files that changed. A small folder icon marks the collection.
- **Open collection folder…** in the import menu opens a folder someone else keeps,
  for instance one you have just cloned.
- **Changes on disk** from a pull, a checkout or an edit by hand are read in when the
  app starts and whenever it comes back to the front, if the collection has not been
  changed in the app since. If both changed, neither is written over the other: the
  collection is marked, and its menu offers **Reload from folder** to take the files or
  **Keep mine, over the folder** to write the app's copy. **Reload from folder** also
  reads the files again at any time.
- **Credentials are not written.** Passwords, tokens, keys, secret variables and
  headers such as `Authorization` are blank in the files, unless the value is only a
  `{{variable}}`. Their values stay in the workspace on your machine and are put back
  when the folder is read, matched by the request's place and name, or failing that
  by its method and address. Someone opening the folder for the first time fills in
  their own.
- **What else is in the folder is left alone:** a README, a `.git` directory, anything
  that is not a request file or a folder reqorb made. Deleting a request deletes its
  file.
- **When the folder cannot be read or written** the icon turns into a warning that
  says why, such as a merge conflict left in a file. The collection is then not
  written over what is there until it reads cleanly again; your changes are still
  saved in the workspace.
- **Stop keeping in folder** leaves the files where they are.
- **Environments** can go with the collection: choose its folder under **Kept in** in
  **Manage environments**. Each is written to `environments/<name>.env.json` with its
  credentials blank, as for requests, and is read back, added or removed when the
  folder changes. Unlinking the collection keeps them in the workspace.

Standalone requests, cookies and history are not kept in folders. A
request that is renamed and given a new address in the same pull comes back without its
credentials. The CLI reads such a folder wherever it reads a collection file, and
writes one with `reqorb export … -f folder -o <dir>`.

## Running a collection

**Run…** in a collection's menu, the arrow beside a folder, or the arrow above the
standalone requests opens the runner. It lists what it will send, each of which can be
unticked, and then sends them in order.

- **Passing values on:** cookies and captured variables go from each request to the
  ones after it, so a login request can hand its token to the rest.
- **Pass or fail:** a request with tests is judged by them alone; one without passes
  on any status below 400. A failed request is shown open, with its tests, the error
  or the start of the response.
- **Iterations** repeats the whole list. **Delay** waits between requests. **Stop at
  the first failure** ends the run there.
- **Data file:** a CSV file with a header row, or a JSON array of objects. The
  requests are gone through once for each row, with the row's columns as variables.
  They outrank the environment's and the collection's; a value captured during the run
  outranks them. With a data file, Iterations says how many of its rows to use.
- **Stop** ends the run once the request in flight has been answered.
- WebSocket and gRPC requests are listed but left out, since a run cannot hold a
  conversation. Everything sent is in the history and the session, like any request.

`reqorb run` does the same from the command line with `--data`, `-n/--iterations`,
`--delay` and `--bail`. In the app the list of results is not kept after the runner is
closed.

## Scripts

The **Scripts** tab holds two pieces of JavaScript: one run before the request is sent,
and one run on its response. They are for what one-line tests and captures cannot say:
a value worked out from another, a loop over a list, a check with an `if` in it.

```js
// Before the request
const stamp = String(Date.now());
vars.set('stamp', stamp);
request.setHeader('X-Stamp', '{{stamp}}');
request.body = { name: vars.get('user'), at: stamp };

// After the response
const order = response.json();
test('is an order', () => {
  expect(response.status).toBe(201);
  expect(order.items).toHaveLength(2);
});
vars.set('orderId', order.id);
console.log('made', order.id);
```

- **Before the request** a script sees `request` as it is written, with its
  `{{variables}}` not yet filled in: `method`, `url`, `body`, `headers`,
  `header(name)`, `setHeader(name, value)` and `removeHeader(name)`. What it sets with
  `vars.set` can be used by those variables. If it fails, nothing is sent and the error
  says which line.
- **After the response** a script sees `response`: `status`, `statusText`, `time`,
  `size`, `body`, `headers`, `header(name)` and `json()`; and the request as it was
  sent. Each `test(name, fn)` passes unless it throws, and is listed with the request's
  other tests. A script that fails outside any test counts as one failed test.
- **`expect(value)`** reads as Jest does (`toBe`, `toEqual`, `toContain`,
  `toHaveProperty`, `toBeGreaterThan`, `toMatch`…) and as Chai does (`to.equal`,
  `to.eql`, `to.include`, `to.be.above`, `to.have.property`, `to.be.a('string')`,
  `not`…). `assert(condition, message)` is there too.
- **Variables:** `vars.get`, `vars.set`, `vars.unset`, `vars.has` and
  `vars.replaceIn(text)`. What a script sets is kept like a capture, for the requests
  that follow, until the session is cleared. Unsetting hides a variable from this
  request only.
- **`console.log`** output is shown under **Console** in the response's Tests tab, and
  by the CLI and the runner.
- **Postman scripts** run as they are for the common part of `pm`: `pm.test`,
  `pm.expect`, `pm.response` (`code`, `json()`, `text()`, `headers.get`,
  `to.have.status`, `to.be.ok`…), `pm.request` (`url`, `method`, `headers.add`,
  `upsert`, `remove`) and `pm.variables`, `pm.environment`, `pm.collectionVariables`
  and `pm.globals`, which here are all the same set of variables. Importing a Postman
  collection brings its scripts along, a folder's in front of each request's inside
  it, and exporting to Postman writes them back.

A script can reach nothing but the request, the response and the variables: no files,
no network, no timers, so `pm.sendRequest`, `require`, `setTimeout` and `fetch` are not
there, and an import says so when a script uses the first two. A script that runs for
more than ten seconds, or holds more than 512 MB of memory, is stopped. A script can read every variable, credentials
included, so scripts that came from elsewhere (an import, a collection folder opened
from disk, or one whose scripts changed in a pull) do not run until you allow them.
The same goes for files such a collection would read from your disk and send. The
first send or run from it shows its scripts and files and asks: allow them from now
on, send without the scripts this time, or cancel. Scripts are not run for WebSocket or gRPC requests, and Bruno
and curl exports leave them out. In the CLI, `--pre-script` and `--post-script` take a
script or `@file`.

[docs/scripts.md](docs/scripts.md) lists every name a script can use, each assertion and
its aliases, and which parts of Postman's `pm` work.

## Authorization

A request can carry one of: API key, bearer token, JWT bearer, basic, digest, OAuth 1.0,
OAuth 2.0 (client credentials, password, or a pasted token), Hawk, AWS Signature v4, NTLM
or Akamai EdgeGrid. Field names match Postman's, and values may use `{{variables}}`.

```bash
reqorb GET https://httpbin.org/basic-auth/me/pw -u me:pw
reqorb GET https://httpbin.org/digest-auth/auth/me/pw --digest -u me:pw
reqorb GET https://httpbin.org/bearer --bearer abc123
reqorb GET https://api.example.com --auth awsv4 \
    --auth-param accessKey=AKIA... --auth-param secretKey=... --auth-param service=execute-api
```

## Request bodies

A request body is one of: none, form-data (multipart, with text or file fields),
x-www-form-urlencoded, raw text, binary (a file's bytes), or GraphQL (see below).

```bash
reqorb POST https://httpbin.org/post -F title=Hi -F doc=@notes.txt
reqorb POST https://httpbin.org/post --binary photo.png
```

## Streaming responses

A response is shown from the moment its status and headers are in, and its body as it
arrives, so a slow or endless one does not leave the pane blank.

- **Server-Sent Events:** a `text/event-stream` response gets an **Events** tab that
  lists each event with its type, id and data as it comes, and follows the newest
  unless you scroll up to read. The **Body** tab has the same stream as text.
- **Stop:** while a response is arriving the Send button reads **Stop**. It ends the
  send and keeps what had arrived, marked **Stopped**; tests and captures run on that
  part. Before any answer the button reads **Cancel**, and nothing is kept.
- **Large bodies:** event streams and newline-delimited JSON are always shown as they
  arrive. Any other body is shown live up to 256 KB; past that its size is counted and
  the body appears once it is whole.
- **Timeouts:** a request's timeout covers the whole response, so a stream needs it
  left at none, which is the default.
- **CLI:** `reqorb GET <url>` prints an event stream or newline-delimited JSON line by
  line as it arrives, and Ctrl-C ends it cleanly.

A response that fails part way is reported as an error and what had arrived is not
kept. The runner waits for each response to end, so it is not for endless streams.

## Tabs

Each request opens in a tab of its own, with its own response, so one can be compared
with another or left half-written while a second is sent. A request that is already
open is brought forward rather than opened twice, and a tab nothing has been done in
is reused. A dot marks a tab with unsaved changes to a saved request; closing it asks
whether to save them. `⌘N` opens a tab and `⌘W` closes one (`Ctrl` elsewhere), as does
the middle mouse button; `⇧⌘T` opens the tab closed last again. A right click on a tab
(or a long press) closes the others or those to its right, or duplicates it as a
request not yet saved.
`⌘1` to `⌘8` go to a tab by its place and `⌘9` to the last; `Ctrl-Tab` and
`Ctrl-Shift-Tab` (or `⌘⇧]` and `⌘⇧[`) go to the next and previous. `⌘.` stops a send
or a call that is under way. Deleting a request, folder, collection or environment, or
clearing the session, offers **Undo** until the next message replaces it; `⌘Z` outside a
text field does the same.

A tab is dragged to another's place with the mouse. In the sidebar a saved request is
dragged onto another to go before it, or onto a collection, a folder or the
**Requests** heading to go to its end (hold it first on a touch screen); **Move to…**
in its menu does the same from a list. A request that is open stays open on its tab
wherever it goes. The sidebar's right edge is dragged to make it wider or narrower,
and a double click puts it back.

A right click on a saved request or a collection in the sidebar offers what the `⋯`
at the end of its row does. On a Mac the menu bar has everything too: **File** (new,
open, import, save, tabs), **View** (sidebar, the size of code, tabs), **Request**
(send, stop, code, environments), **Tools** (history, specs, the HAR analyser) and
**Help › Keyboard Shortcuts**, which `⌘/` shows anywhere. Elsewhere the same menus
are behind the `⋮` button beside the environment. `⌘+` and `⌘-` make code
larger and smaller, and `⌘0` puts it back. The window opens where, and as large as, it
was left.

A curl command pasted where the address goes, such as one copied from a browser's
network tab, fills in the method, address, headers and body.

`⌘K` (or the magnifier beside the environment) opens a box that finds things by a few
letters of their name, in order: `crord` finds "Create order". It lists open tabs,
saved requests with the collection and folder they are in, environments to switch to,
and the app's actions, such as running a collection or importing a file. The arrows
move through the list and Return chooses.

When the request is too narrow for all its sections (Params, Headers, Body and the
rest), a button at the end of their row lists them all.

The line between the request and the response has a grip in the middle: drag it to
give either more room, or double-click it to put it back; it stays where it is left
from one launch to the next. The sidebar's list keeps its
scrollbar on show, so it is plain when there are more requests below.

## The code editor

Raw bodies, GraphQL queries and variables, WebSocket and gRPC messages, tests and
captures, bulk-edited params and headers, environment variables, and response bodies
share one editor.

- **Colouring** for JSON, GraphQL, XML and HTML, and JavaScript. A raw body is coloured
  as its **Type**, or by how it starts when none is chosen; a response by its
  `Content-Type`. `{{variables}}` stand out in any of them. Lines of `name=value` or
  `name: value` show the name, a `#` line that is switched off and the word `secret`
  apart; tests show what they read and how they compare. Text over 200 KB is shown
  plain, so that scrolling stays quick.
- **Line numbers** that stay with their lines when long ones wrap.
- **Brackets:** the partner of the bracket beside the caret is marked. Typing `{`, `[`,
  `(` or `"` adds the closing one, a new line keeps the indentation and goes a level
  deeper after an opening bracket, and `Tab` / `Shift+Tab` indent and outdent the
  selected lines by the indent chosen in Settings.
- **Find and replace:** `⌘F`, or the magnifier in the corner, finds text without regard
  to case; `Enter` and `Shift+Enter` step through the matches. It works in responses
  too. Where the text can be edited, the arrow beside the search (or `⌘⌥F`) adds a
  **Replace with** field: **Replace** changes the match the search is on and moves to
  the next, **All** changes every one as a single edit.
- **Folding:** in a JSON, GraphQL or JavaScript response, an arrow in the gutter beside
  a line that opens a `{`, `[` or `(` folds everything up to its partner into `…`. The
  line numbers keep their places, so a gap shows what is folded. Searching unfolds
  everything. Folding is for responses only, not for text being edited.
- **Completion:** typing `{{` lists the variables in reach: the active environment's,
  the collection's, and those captured this session. In a GraphQL query, once the
  schema has been fetched, the fields of the type being selected from and the
  arguments of the field being called are offered as you type, with their types;
  `Ctrl+Space` asks for the list before anything is typed. Arrow keys and `Enter`
  or a tap pick one, `Esc` dismisses.

## Large files

Every code field stays quick at any size. Past a megabyte, as when a large body is
pasted in, the field turns into the large-file editor: still editable, with the
partner of the bracket beside the caret marked and brackets and quotes closed as they
are typed, though without completion or folding. A raw body over 16 MB is saved with
the request, so the body offers **Send from a file** instead, which sends the file as
it is.

A response over 16 MB is written to a temporary file as it arrives instead of being
held in memory, and shown from there; **Open to edit** opens it like a file. Tests,
captures and scripts read it back when it is under 256 MB; past that, scripts see its
first megabyte. History keeps only the start of a large body.

Text over a megabyte, whether a response, an API spec or a file, opens in a view that
reads only what is on screen, so a gigabyte opens as fast as a line. It is coloured and
numbered, a line over 2 KB goes on over several rows, and a bar at the top shows how
far the lines have been counted. `⌘F` finds text, with **Aa** to match case, **W** for
whole words and **.\*** for a regular expression; matches are counted as the search
goes, and `Enter` steps through them.

JSON, whatever its size, can be shown as a **Tree** (beside **Pretty** and **Raw** in a
response, and under the view button of **Open file…**): each object or array opens to
list what is in it, 200 at a time, and only that much of the text is read. Tapping a
value, or the button at the end of its row, shows it selected in the text. A large
JSON response is indented for **Pretty** a megabyte at a time, into a file of its own,
with a bar showing how far it has got. A binary response or file can be shown as its
bytes in hexadecimal, sixteen to a row, with the characters beside them.

**Open file…** in the sidebar, the `⌘K` box or `⌘O` opens a file to edit there:

- Typing goes through the system's input method, so accents and Chinese or Japanese
  input work. The arrows move by character (with `⌥` by word, `⌘` to the ends of the
  line or the file); `⇧` selects as they move. `⌘Z` and `⇧⌘Z` undo and redo,
  typing a run at a time. `Tab` and `⇧Tab` indent and outdent the selected lines, and
  a new line keeps the indentation.
- `⌘⌥F`, or the arrow beside the search, adds **Replace with**: **Replace** changes the
  match the search is on, **All** changes every one as a single edit.
- `⌘S` saves and `⇧⌘S` saves a copy elsewhere. A line along the bottom shows the line
  and column, what is selected, and the file's size and language.
- If another program changes the file, it is read again; if there are edits, a notice
  offers to reload it or keep them, and saving over it is asked about first. Closing
  with unsaved edits asks whether to save them.
- The view button shows the file as text, as bytes, or, for JSON, as a tree, and
  offers **Format JSON** and **Minify JSON**, which rewrite the whole file a megabyte
  at a time; saving then writes the result over it.
- On iPad a picked file is a copy, so it is exported (up to 64 MB) rather than saved.
- With a finger, a tap places the caret, and a long press or a double tap selects a
  word, with handles to drag either end and a menu to cut, copy, paste or select all.
  Dragging on after a long press selects as the finger goes.
  A right click brings up the same menu. With VoiceOver on, each line is read with its
  number, and moving the caret reads the line it moves to.

## Code generation

The **`</>`** button beside **Send** shows the request as code. Pick a language, then
**Copy** it or **Save to file…**; the language is remembered for the next time.

| Language | Client | Language | Client |
| --- | --- | --- | --- |
| Shell | curl | Kotlin | OkHttp |
| JavaScript | `fetch`, or axios | Swift | URLSession |
| TypeScript | `fetch` | C++ | libcurl |
| Python | requests | C# | HttpClient |
| Go | net/http | PHP | cURL |
| Rust | reqwest | Ruby | Net::HTTP |
| Java | java.net.http | Dart | package:http |
| | | PowerShell | Invoke-WebRequest |

The code is the request as it would be sent now:

- **Variables are filled in** from the active environment, the collection and what
  was captured this session, so that it runs as it stands. A `{{variable}}` with no
  value is left as written and named in a comment on the first line.
- **Authorization** that is a header or a query parameter is written as one: Basic,
  Bearer, API key and an OAuth 2.0 token already fetched. Types reqorb computes for each
  send (Digest, OAuth 1.0, Hawk, AWS, NTLM, EdgeGrid, JWT) are left out, with a comment
  saying so; curl alone has options of its own for Digest, NTLM and AWS.
- **Bodies:** a JSON body is written as a value in JavaScript, TypeScript and Python
  and as text elsewhere; form-data uses each client's own multipart support, with
  files read from the paths in the request; a binary body is read from its file;
  url-encoded fields and GraphQL queries are written as the body they become.
- **The timeout** is carried over. Other per-request settings (redirects, certificate
  checks, HTTP version) and cookies from the jar are not.

Text is escaped for each language, so quotes, `$`, backslashes and line breaks in a
header or body come out as they went in. WebSocket and gRPC requests have no code.

On the command line, `--code <language>` prints a request instead of sending it, and
`reqorb code <file> [name] -l <language>` writes one from a collection. Short names
such as `js`, `py`, `ts`, `c++` and `c#` are understood.

## GraphQL

Choose **GraphQL** on the Body tab. The query and its variables are written separately
and sent as the JSON a GraphQL server expects, with `Content-Type: application/json`.
A new request moves to `POST`; set the method to `GET` to send the query in the URL.

- **Variables** are a JSON object. `{{variables}}` work in both the query and the
  variables, and are filled in before the JSON is checked, so `{"id": {{userId}}}` is
  fine. Variables that are not valid JSON once filled stop the send with the reason.
- **Schema:** **Fetch schema** asks the server to describe itself, using the request's
  own headers and authorization. Browse or search its types and fields, and press
  **Use** on a query or mutation to have it written out: required arguments become
  variables and the plain fields of the result are selected. The schema is kept per
  address for the session; the button beside it fetches it again.
- **Checks as you type:** a syntax error is shown under the query with its line and
  column. When a query holds several operations, a picker chooses the one to run.
  The format button re-indents the query.
- **Errors:** GraphQL servers answer `200` even when a query fails. reqorb lists the
  response's `errors` above the body, and the CLI prints them and exits with 1 unless
  the request has tests of its own to decide. Test them like any other field:
  `body.errors missing`, `body.data.user.id == 7`.
- **Formats:** Postman GraphQL bodies import and export as GraphQL, and Bruno export
  writes a GraphQL request. curl and HAR have no notion of GraphQL, so they carry the
  JSON; importing either turns a body that is a GraphQL request back into one, and
  names requests from a HAR file by their operation. The HAR analyser shows each
  call's operation and flags responses that report errors behind a successful status.

```bash
reqorb POST api.example.com/graphql --graphql @query.graphql --variables @vars.json --operation Users
```

### Subscriptions

Sending a query whose operation is a `subscription` subscribes, at the same address as
any other query. Each result the server sends is listed in the **Events** tab as it
arrives, and **Stop** ends the subscription.

- **WebSocket first:** reqorb opens a WebSocket at the address (`http(s)://` is read as
  `ws(s)://`) and speaks `graphql-transport-ws`, or the older `graphql-ws` if that is
  what the server chooses. The request's headers go with the handshake and again in
  the opening message, where some servers look for the token.
- **Server-Sent Events otherwise:** if the server will not open a WebSocket there, the
  subscription is sent as a POST asking for `text/event-stream`. An address written
  with `ws://` or `wss://` is only ever tried as a WebSocket.
- **What comes back:** each result is an event named `next` holding the JSON the server
  sent, and an `error` event if it ended badly. Over a WebSocket the status reads
  `101 Switching Protocols`; tests and captures see the events as text, not as one
  JSON body.
- **CLI:** `reqorb POST <url> --graphql 'subscription { … }'` prints results as they
  arrive until the server completes or you press Ctrl-C.

Authorization that needs extra round trips (Digest, NTLM, OAuth 1.0 and the like)
cannot go with a WebSocket handshake, so such a request falls back to Server-Sent
Events. The errors of a subscription's results are not picked out under the status
line as they are for a query.

Not supported yet: persisted queries and file uploads.

## HAR, WebSocket and gRPC

- **HAR:** every HTTP exchange is recorded, including redirects and authorization round
  trips. The app exports the session from the response pane or the sidebar; the CLI
  writes it with `--har FILE` on a send or a `run`. Importing a HAR file, from reqorb
  or from a browser's developer tools, makes a collection with one request per entry;
  the recorded responses are not kept.
- **WebSocket:** choose `WS` where the HTTP method goes. Headers and header-based
  authorization go with the handshake; `http(s)://` addresses are read as `ws(s)://`.
  The log lists what was sent and received with the time of each. The magnifier
  filters it by text and by direction, and a line with more to show (JSON, binary
  data, the handshake's headers) opens with the arrow at its end and can be copied.
  The log stays where you scrolled to while new lines arrive. **Save** writes the
  conversation as a HAR file, with the messages where browsers put them
  (`_webSocketMessages`), and the graph button opens it in the HAR analyser;
  `reqorb ws … --har FILE` does the same from the command line.
- **gRPC:** choose `GRPC`. Methods come from server reflection or a `.proto` file, and
  messages are written as JSON. A call sends all its messages first, which covers
  unary and all three streaming kinds; separate the messages of a client stream with a
  line of `---`. Responses are listed as they arrive, and **Stop** ends a server stream
  that would otherwise go on, keeping what came (the status then reads `CANCELLED`). A
  server stream has no time limit; other calls give up after 30 seconds. Messages cannot
  be added to a client stream once the call has started. An address without a scheme is not encrypted;
  use `https://` or `grpcs://` for TLS.

WebSocket and gRPC requests are saved in reqorb's own format only; Postman, Bruno and
curl exports leave them out.

## Analysing a HAR file

In the app, choose **Analyse HAR file…** from the import menu, or click the **Session**
row in the sidebar to analyse what you have sent so far. `reqorb analyze FILE` prints
the same report, and `--json` gives it as JSON for scripts. The report has:

- totals: requests, failures, bytes transferred, and the time from first to last
- requests grouped by status, host and kind of content
- every request with its status, size and time, on a timeline in the app
- WebSocket connections with how many messages went each way, and the messages
  themselves
- findings, most serious first: requests with no response, 5xx and 4xx errors,
  requests of a second or longer, responses over 1 MB, credentials in URLs, plain
  `http://` or `ws://` to a remote host, cookies without `Secure` or `HttpOnly`,
  requests the browser held in its queue for half a second or more, CORS preflights
  answered without `Access-Control-Max-Age`, static files without caching headers,
  uncompressed text over 10 KB, redirects and repeated requests

In the app, clicking a finding or a line under **Status**, **Hosts** or **Content**
narrows the request table to the requests it is about, and the filter box narrows it
by address, method, status or kind. Clicking a request shows its headers, bodies,
timing phases, HTTP version and server address.

A WebSocket connection is listed as `WS` with its message counts (`↑3 ↓12`), and
opens on a **Messages** tab: each message with its direction, the time since the
connection started and its size. The messages can be filtered by text and direction,
and one opens to show JSON indented. The messages are read from `_webSocketMessages`,
which Chrome, Firefox and reqorb's own logs write; `reqorb analyze FILE --messages`
prints them. A connection or an event stream is open on purpose, so neither counts as
a slow request. Up to 5,000 messages of a connection are listed, each up to 64 KB;
the rest are counted.

**Import as collection** keeps the ticked
requests, which is how to pick the API calls out of a browser archive. The compression check is
skipped for archives reqorb recorded itself, as it stores responses decompressed.

## Redacting exports

Every export in the app opens a short dialog with a **Redact sensitive data** checkbox;
the CLI has `--redact` on `export` and alongside `--har`. Redaction replaces these with
`[REDACTED]`:

- `Authorization` credentials (the scheme is kept), cookie values, and headers such as
  `X-Api-Key`
- URL passwords and query parameters such as `api_key` or `access_token`
- JSON and form fields named like a credential (`password`, `client_secret`, `token`…)
- the secret fields of a request's authorization, and variables named like a credential

A value that is only a `{{variable}}` is left alone, so a redacted collection still
works once the variables are filled in. Values are found by the name they are stored
under, so a secret in free text or under an unrelated name is not caught: look the
file over before sharing it.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) covers setting up, the checks to run before pushing,
and how changes are written. The guides in [docs/](docs/) go further:

- [Architecture](docs/architecture.md): the crates, the app, and a request's path from a
  click to the network
- [Development](docs/development.md): running the app and the CLI, changing the bridge,
  debugging
- [Testing](docs/testing.md): the four layers of tests and when to use each
- [Extending reqorb](docs/extending.md): adding a format, a code language, an auth type,
  a setting or a bridge call
- [Releasing](docs/releasing.md): versions, signing, and the app icon
- [File formats](docs/file-formats.md): reqorb files and collection folders, field by
  field
- [Script reference](docs/scripts.md): everything a script can use
- [Troubleshooting](docs/troubleshooting.md): common problems and their fixes

[CHANGELOG.md](CHANGELOG.md) lists what changed in each release.

## License

MIT. See [LICENSE](LICENSE).
