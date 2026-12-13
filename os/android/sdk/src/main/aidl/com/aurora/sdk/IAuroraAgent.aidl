package com.aurora.sdk;

import com.aurora.sdk.IAgentListener;

// The agent system service, for the shell and for apps that hold
// com.aurora.permission.USE_AGENT (system UI, the companion-link service).
interface IAuroraAgent {
    // Handles an utterance (speech already turned into text). Returns an AgentTurn as JSON.
    String handle(String utterance);
    // Answers a confirm card by its token.
    String answerConfirm(String token, boolean yes);
    // Installed apps, model tier, device state, as JSON.
    String state();
    // Proactive cards: notifications, timers going off, navigation turns.
    void addListener(IAgentListener listener);
    void removeListener(IAgentListener listener);
}
