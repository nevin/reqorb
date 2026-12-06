# Changelog

What changed in each release of reqorb, newest first. Add a line under **Unreleased**
with every change a user would notice; [Releasing](docs/releasing.md) moves them under
the new version when it is tagged.

## Unreleased

- **Compare responses:** a response can be compared with the one before it in the same
  tab, with another tab's, or with one from the history, and the history compares any
  two sends, or a send with the one before it. JSON is compared value by value, so keys
  in another order do not count, with each change's path ready to copy into a test; the
  bodies are also shown line by line, and headers that change on every response, such
  as dates, are hidden until asked for.

- A change made just before quitting, or before the iPad app goes to the background, is
  saved; it could be lost before.
- Two saves of the workspace never overlap, so an older one can no longer be left on disk
  after a newer one.
- On Linux, large responses and copies of files being saved are kept in your own cache
  folder (`~/.cache`), readable by you alone, instead of the shared `/tmp`, where another
  user of the machine could read or replace them. On every system the files are made
  readable by their owner alone, and a link left in their place is never followed.
- The app's identifier is now `com.codersworld.reqorb`, for signing and the App Store.
  On macOS this gives it a new data folder: to keep a workspace from 1.0, quit reqorb
  and copy `workspace.json` from
  `~/Library/Containers/dev.reqorb.reqorb/Data/Library/Application Support/dev.reqorb.reqorb/`
  to the same place under `com.codersworld.reqorb`.
- On a Mac the menu bar now has the app's commands: **File**, **View**, **Request** and
  **Tools** menus, **Settings…** (`⌘,`) and **Help › Keyboard Shortcuts**.
- `⌘/` lists every keyboard shortcut, on any platform.
- A right click on a tab closes the others or those to its right, or duplicates it;
  the middle button closes it, and `⇧⌘T` opens the tab closed last again.
- A right click on a saved request or a collection in the sidebar shows its actions,
  which now include **Open** and **Copy address** for a request.
- A curl command pasted where the address goes fills in the whole request.
- `⌘+`, `⌘-` and `⌘0` change the size of code.
- The Mac window opens larger the first time, and after that where it was left.
- History, API specs, Open file, the HAR analyser and Settings sit side by side at the
  foot of the sidebar, leaving the height to the list of requests.
- Tabs are dragged into another order with the mouse.
- A saved request is dragged to another place, collection or folder in the sidebar, or
  sent there with **Move to…**; a tab open on it follows it.
- The sidebar's edge is dragged to change its width, which is kept.
- With nothing saved yet, the sidebar offers buttons to import a file, paste curl or
  JSON, open a collection folder or start a collection.
- On Windows, Linux and iPad, a `⋮` button holds the menus the Mac has in its menu bar.
- A request's sections sit closer together, so more of them fit beside the response.
- **WebSocket logs in the HAR analyser.** A connection recorded by Chrome, Firefox or
  reqorb is listed with its message counts and opens on a **Messages** tab, where the
  messages can be filtered by text and direction and opened to read JSON indented.
  `reqorb analyze FILE --messages` prints them. A connection or an event stream no
  longer counts as a slow request, and plain `ws://` is reported as unencrypted.
- **The WebSocket log** can be filtered by text and direction, a line opens to show
  JSON indented, binary data as hexadecimal or the handshake's headers, and can be
  copied. The log no longer jumps to the end while you read further up. It can be
  saved as a HAR file or opened straight in the HAR analyser; `reqorb ws` has
  `--har FILE` and `--redact` for the same.
- **HAR analyser:** clicking a line under Status, Hosts or Content narrows the table
  to those requests. Three new findings: requests the browser held in its queue,
  CORS preflights that are not remembered, and static files without caching headers.
  A request's detail shows its HTTP version and server address.

## 1.0.0 – 2026-10-18

The large-file editor: text of any size, up to a gigabyte or so, opens at once to read,
search, edit and save. This is also the first release published with downloads; the
runs for 0.1.0 and 0.2.0 stopped at the Windows build.

- **Open file…**, in the sidebar, the `⌘K` box and `⌘O`, opens a file of any size to
  read and edit: a gigabyte opens at once. Typing works with accents and Chinese or
  Japanese input, with undo, cut, copy and paste, indenting, and find and replace.
  Saving keeps the file's other changes in mind: one made by another program is read
  again, or, if there are edits, saving over it is asked about first. On iPad, where a
  picked file is a copy, it is exported instead.
- A response over 16 MB is written to a file as it arrives, rather than held in
  memory, and shown from there, however large. Copy, save, tests and captures still
  see all of it, up to 256 MB, and **Open to edit** opens it in a page of its own.
- JSON of any size can be explored as a **Tree**, opened a level at a time, in a
  response or a file. A large JSON response is indented for **Pretty** without being
  parsed whole, and **Open file…** can format or minify a JSON file however big.
- In a JSON tree, a value can be shown in the text: tap a value, or the button at
  the end of its row, and the text opens with it selected.
- Binary responses and files can be shown as bytes, in hexadecimal.
- Any code field, such as a request body, stays quick past a megabyte: pasting in a
  20 MB body no longer stalls the app, and it can still be edited, with brackets
  matched and closed as they are typed. A raw body over 16 MB offers to be sent from a
  file instead, and API specs over a megabyte can now be edited too.
- On iPad, the large-file editor selects a word with a long press or a double tap,
  with handles to drag either end, and a menu to cut, copy, paste or select all; a
  right click brings the same menu up on the Mac. Screen readers hear each line by
  its number, and the line the caret moves to.
- On iPad, dragging on after a long press selects as the finger goes.
- Colours in the large-file viewer stay right where a string or a comment runs from
  one screenful into the next, and through a long line split over rows: a 44 MB
  line of JSON is coloured as it reads at any point along it.
- On an iPad with 3 GB of memory or less, such as an iPad Air 2, responses go to a
  file from 8 MB rather than 16. Formatting JSON, or indenting a large response,
  first checks there is room for it, and a full disk is said plainly.

## 0.2.0 – 2026-10-17

- Responses and API specs over a megabyte open at once, however large, in a new viewer
  that colours, numbers, selects, copies and searches them. Search can match case, whole
  words or a regular expression, and reaches the end of a 20 MB response in a moment.

## 0.1.0 – 2026-10-17

The first release: the request engine, the `reqorb` command, and the app for macOS and
iPad. The [README](README.md#features) lists what they do.
