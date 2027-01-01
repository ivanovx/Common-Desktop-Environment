// An action and its arguments become a command or a message (DtSvc
// Action.c, ActionTt.c: the substitution of keywords). Nothing is run here.

public enum ActionPlan: Equatable, Sendable { 
    case command(CommandPlan), message(MessagePlan) 
}
