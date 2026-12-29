The engine of [sanguina](https://github.com/rafadc/sanguina) past v0.2.1, commit bc49bec of 28 December 2026 (MIT, see LICENSE and THIRD-PARTY-NOTICES.md). These are the files of its `engine/`; its reader, its command and its tools are left out.

To take a newer one: the files of its `engine/` as they are in one commit, and then our changes merged in three ways, with those of bc49bec as the base.

Local changes:

- `text.blood`: `Glyph.from` is public and set on every letter, so the reader can follow the order of the content stream.
- `nav.blood`: `Doc.links` also gives the links that go nowhere (programs, other files, scripts), so the reader can say that it refuses them.
- Photographs apart from the rest of a page, so that the reader can change its colours and leave them alone. All of the logic is in a new file, `photo.blood`: it finds the photographs in the display list and draws them again alone, with their clips, groups and soft masks. The rest are the places that call it: `Doc.apart` (`doc.blood`) asks for them, `Drawn.photos` (`page.blood`) has them, `Image.tones` (`shade.blood`, `image.blood`) says how much a picture looks like a photograph, `Scene.photos` and `Scene.apart` (`scene.blood`) carry them from batch to batch, `later.blood` tells the threads that read pictures, and `Gen.group_picture` (`interp.blood`) takes no picture of a large group, in which a photograph could not be told from the rest. Without `Doc.apart` nothing is done.
- `Doc.unmarked` (`doc.blood`, `page.blood`): highlights and sticky notes are left out of the drawing, because the window draws them.
- `Doc.unboxed` (`doc.blood`, `annot.blood`): the borders of links are left out of the drawing, and `PageLink.boxed` (`nav.blood`) says which links have one, by the same rule (`Doc.boxed`), because the reader can choose a line under the words or no mark.
- `Fonts.letter` (`system.blood`): a letter of a font that is not in the file is looked for in our own font of that family before the one that `Doc.installed` gives, and that one is opened only when it is needed. It has a single style, so bold text of such fonts lost its weight, and it takes 23 MB.
- `Gen.inline_image` (`interp.blood`): the data of an inline image in base 85 ends at its `~>`. Before, a line that ended with the letters EI cut it short.
- `trim` (`text.blood`): a letter ends where the next one begins. Some fonts do not say how wide their letters are, and the content takes back what is too much: each letter of such a text was a line of its own.
- `Gen.choose_font` (`interp.blood`): text in a font that the page does not have is drawn in ours for Helvetica, or for the signs of forms, as other readers do it; before, it was left out. `Doc.own_font` (`annot.blood`) is a part of `Gen.styled` that both use now.
