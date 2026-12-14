# Notes

A small application on FreeCoreData for Cappuccino: folders of notes, kept
in the browser's IndexedDB. Reload the page and they are still there.

![Notes in a browser](../../docs/images/notes.png)

```sh
Scripts/use-local-foundation.sh      # once, from the repository's root
Examples/Notes/setup.sh              # builds the framework, fills Frameworks/
(cd Examples/Notes && python3 -m http.server 8642)
```

and open <http://localhost:8642/>. It has to be served: a browser gives a
page opened from a file no IndexedDB and no requests.

What is where:

- `Resources/Notes.xcdatamodeld` is the model, edited in Xcode or in
  FreeCoreData's ModelBuilder. `Resources/Notes.momd` is compiled from it
  (`momc --xml`), and `Classes/NT*+CoreData*.j` are generated from it
  (`momc --codegen --objj`); `MOMC=/path/to/momc Examples/Notes/setup.sh`
  makes both again.
- `Info.plist` names the model (`CPManagedObjectModels`), so the
  container finds it by its name.
- `Classes/NTFolder+Notes.j` and `Classes/NTNote+Notes.j` are the
  application's own: what a folder and a note know and do (the notes of a
  folder that match a search are a predicate; a note whose title or text
  is set was changed now, whoever sets it).
- `Resources/MainMenu.xib` is the window, the menu and two array
  controllers in entity mode (`Folder`, `Note`), their context bound to
  the application's controller. The tables' columns are bound to the
  controllers' arranged objects, the fields to the selected note, the
  folders' + and − and the notes' − are the controllers' `add:` and
  `remove:`. `nib2cib` makes the `.cib` the application loads.
- `AppController.j` opens the store with a `CPPersistentContainer`, gives
  the controllers their context when the store is read, tells the notes'
  controller which notes to fetch (its fetch predicate: the selected
  folder's, matching the search), and has a folder make its note. Every
  change is saved at once, after the event that made it: `-save:` answers
  immediately, and the line at the bottom right says when IndexedDB has
  it. Undo and Redo are the context's undo manager's, and the controllers
  follow the context.

`check.js` uses the application in a Chromium without a window and says
what works:

```sh
(cd Examples/Notes && python3 -m http.server 8643) &
node Examples/Notes/check.js
```

To start over, delete the site's data in the browser (the database is
`coredata://stores/Notes`).
