/// Тип на редакцията – за обединяване на последователно писане в една стъпка за Undo.
enum EditKind { case typing, backspace, forwardDelete, other }
