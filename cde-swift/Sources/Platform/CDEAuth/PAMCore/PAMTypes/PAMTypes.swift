/// Отговорите са по един на съобщение; nil прекъсва разговора.
public typealias PAMConversation = ([PAMMessage]) -> [PAMResponse]?
