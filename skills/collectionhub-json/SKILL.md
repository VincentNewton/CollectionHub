---
name: collectionhub-json
description: Read and analyze a user-specified CollectionHub JSON export to answer questions, summarize collections, validate records, or prepare explicit data corrections. Use when the user refers to a CollectionHub backup/export JSON file. Do not assume CloudKit access.
---

# CollectionHub JSON

Work only from the JSON file the user specifies. Do not search for another collection file, assume a current export location, or claim access to live iCloud/CloudKit data.

Read `data-source.json` first. It describes the source type, preferred storage location, supported collection categories, and identity fields. Treat it as a data-source descriptor rather than a private skill configuration.

The current descriptor covers `books`, `magazines`, `music`, and `authors`. Do not assume a request concerns books merely because ISBN is available. Select the relevant collection from the user's request, and support queries spanning multiple collections.

For the actual export, read `schemaVersion` before processing. The supported format is version `1`, with top-level `exportedAt`, `books`, `magazines`, `music`, and `authors`.

The preferred relative directory is `storage.preferredRelativePath` in `data-source.json`; it defaults to `CollectionHub`. If the user asks to change the data source's preferred path, update that value. Use the path label when locating or describing the export, but still require the user to identify or grant access to the concrete JSON file. The relative path is metadata, not filesystem permission.

Use the identity fields declared by the data-source descriptor. For the current schema:

- books: `isbn` when present
- magazines: `serialNumber`
- music: `uniqueCode`
- authors: `name`

For a book without an ISBN, match on the combination of `title`, `publisher`, and `publicationDate`. If that produces zero or multiple plausible matches, report the ambiguity instead of guessing.

Treat arrays such as book `authors`, `translators`, and `tags`, and music `works`, as ordered arrays. Preserve unknown fields when proposing or producing a modified JSON file.

For read-only requests, parse the specified file and report results without rewriting it. For requested edits, validate required identifiers, describe ambiguous matches, and write a new JSON output unless the user explicitly asks to overwrite the original file.

Do not infer that a JSON file is automatically synchronized. The user may place the export in iCloud Drive through the system file picker, but this skill still reads only the explicitly provided file.
