/// What may be wrong before the action is saved.
public enum DefinitionProblem: Error, Equatable {
    case missingName, illegalName, missingCommand, missingVariable, emptyDatatypeList
    case missingDatatypeName, illegalDatatypeName, duplicateDatatypeName, missingCharacteristics
    case noCharacteristic, missingNamePattern, missingContents

    public var message: String {
        switch self {
        case .missingName: "The Action Name is missing.\nPlease enter a name in the 'Action Name' field."
        case .illegalName:
            "The Action Name contains one or more illegal\ncharacters.\nThe following characters should not be used in a name:\n  "
                + Validation.illegalCharacters.map(String.init).joined(separator: " ")
        case .missingCommand:
            "The execute command is missing.\nPlease enter a command in the\n'Command When Action Is Opened (Double-clicked)' field."
        case .missingVariable:
            "A variable name is missing in the\n'Command When Action Is Opened (Double-clicked)' field.\n"
                + "Add a variable name for the label you have entered\nin the 'When Action Opens, Ask Users for' field.\n"
                + "Valid variable names are $*, $1, $2, ..., $9."
        case .emptyDatatypeList:
            "The 'Datatypes That Use This Action' list is empty.\nYou have selected 'Only Above List' in the\n"
                + "'Dropable Datatypes' field.\nChange the Dropable Datatype choice to 'All Datatypes'\n"
                + "or add at least one datatype to the list."
        case .missingDatatypeName: "The Datatype Family Name is missing.\nEnter a name in the 'Name of Datatype Family' field."
        case .illegalDatatypeName:
            "The 'Name of Datatype Family' field contains one or more\nillegal characters.\n"
                + "The following characters should not be used in a name:\n  "
                + Validation.illegalCharacters.map(String.init).joined(separator: " ")
        case .duplicateDatatypeName:
            "A Datatype Family with this name already exists.\nPlease change the name in the 'Name of Datatype Family'\nfield."
        case .missingCharacteristics:
            "The Identifying Characteristics are missing.\nYou must specify the characteristics before the datatype\n"
                + "can be created. Select the Edit button next to the\nIdentifying Characteristics list to specify the characteristics."
        case .noCharacteristic:
            "An identifying characteristic has not been selected.\nSelect one or more of the characteristics\n"
                + "(Name Pattern, Permissions Pattern, or Contents)."
        case .missingNamePattern: "Name Pattern is missing.\nIf Name Pattern is selected, a name pattern\nmust be entered."
        case .missingContents:
            "Contents Pattern is missing.\nIf Contents is selected, then the Pattern field\nunder Contents must be filled in."
        }
    }
}
