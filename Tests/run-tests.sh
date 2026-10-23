#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d /tmp/collectionhub-tests.XXXXXX)
trap 'rm -rf "$build_dir"' EXIT
swiftc -module-cache-path /tmp/collectionhub-module-cache CollectionHubApp/Models/Entities.swift Tests/AuthorIdentityTests.swift -o "$build_dir/author-tests"
"$build_dir/author-tests"
swiftc -module-cache-path /tmp/collectionhub-module-cache CollectionHubApp/Models/Entities.swift CollectionHubApp/Data/SearchNormalizer.swift CollectionHubApp/Data/DatabaseManager.swift CollectionHubApp/ViewModels/CollectionViewModels.swift Tests/LibraryFlowTests.swift -o "$build_dir/library-tests"
"$build_dir/library-tests"
