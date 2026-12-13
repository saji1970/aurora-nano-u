package com.aurora.sdk;

oneway interface IAgentListener {
    // An AgentTurn as JSON that the agent wants to show without being asked.
    void onProactiveTurn(String turnJson);
}
