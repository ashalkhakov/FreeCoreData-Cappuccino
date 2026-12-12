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
- `Classes/NTFolder+Notes.j` and `Classes/NTNote+Notes.j` are the
  application's own: what a folder and a note know and do (a folder's
  notes that match a search are a fetch request with a predicate).
- `Resources/MainMenu.xib` is the window and the menu; `nib2cib` makes the
  `.cib` the application loads.
- `AppController.j` opens the store with a `CPPersistentContainer`, shows
  the objects and passes on what the user does. Every change is saved at
  once: `-save:` answers immediately, and the line at the bottom right
  says when IndexedDB has it. Undo and Redo are the context's undo
  manager's.

To start over, delete the site's data in the browser (the database is
`coredata://stores/Notes`).
