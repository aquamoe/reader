/// Custom book-source entries share a reserved positive range below local books.
const customSourceBookIdStart = 0x40000000;
const customSourceBookIdEnd = 0x5fffffff;
bool isCustomSourceBook(int id) =>
    id >= customSourceBookIdStart && id <= customSourceBookIdEnd;

/// Local originals and virtual series share a reserved identity range.
const localBookIdStart = 0x60000000;
bool isLocalBook(int id) => id >= localBookIdStart;
