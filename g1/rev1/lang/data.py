"""Training sentences: written patterns, plus crowd-written ones from CLINC150 (oos-eval, CC BY 3.0).

A pattern "(take|get) [a quick] photo" stands for all its combinations. {m} is a message for
someone or a note, {n} a telephone number, {c} a colour the glasses can find, {t} a thing."""
import json, random, re

INTENTS = "none text report send note notes find person photo look signal time status off help".split()

BASE = "([the] command (centre|center)|base|hq|headquarters|control|[the] control room|dispatch|the operator|the office|the team)"
P = {
"photo": """
(photo|picture|snap|image|shot) of (the|my|this|that|these|those) {t} [please]
i (would like|'d like|want|need) (a|one) (snap|shot|photo|picture|pic) of (the|this|that|my) {t}
[please] (document|record|capture|photograph) (the|this) (accident|evidence|leak|crack|injury|hole|mess|result|{t}) [please|for the report]
(take|get|shoot) (two|three|a few|some|several|more) (photos|pictures|shots|images)
(capture|photo|picture|click|snap|cheese)
(one|another|a|two) (photo|picture|shot|snapshot) (more|please|now)
(quick|fast|new) (photo|picture|snap|shot)
(freeze|preserve|document|record) (this|the) (view|scene|{t}) [in a (photo|picture)]
i (want|need) to (remember|keep|have) a (picture|photo) of (this|the {t})
(take|make|shoot|get|grab|capture) (a|another|one|one more|a new|a quick|the) (photo|picture|pic|image|snapshot|shot) [please|now|for me|of (this|that|it|the {t}|my {t}|them|him|her|us)]
[can you|could you|please|i want you to] (take|snap|shoot|capture|get) (a|one) (photo|picture|pic|image) [of (this|that|the {t}|this {t})]
(photo|picture|photograph|snapshot|snap|cheese|camera shot) [please|now|of (this|that|the {t})]
(photograph|capture|snap|shoot) (this|that|it|the {t}|this {t}|him|her|them|my {t})
(save|keep|store|record) (a|this) (photo|picture|image|shot|view) [of (this|that|the {t})] [for later]
i (want|need|would like|'d like) (a|another) (photo|picture|image|pic|shot) [of (this|that|the {t}|this {t})]
(i want to|let me|let's) (take|get|snap) a (photo|picture|pic) [of (this|the {t})]
(press|click|hit) the shutter
capture (this|the) (moment|scene|view|{t})
(get|grab) that on camera
(take|do) (it|that) again another (photo|picture)
""",
"look": """
(camera|viewfinder|video|live picture|lens) (on|up|view|please|now)
(show|open|give me|bring up|start) the (video|video picture|camera feed|live video|camera image|moving picture)
what (is|'s) (in front|ahead|before|over|behind) [of] (me|us|the glasses|the camera|there)
(let's|let us|i'd like to) (see|look|take a look|have a look) [at] (what is there|over there|around|what is happening|the scene|out there)
i can't see [anything|well|clearly] (show me|turn on) the camera
(give|get) me (a|the) (view|look|live picture|live feed|video feed|preview)
(where|what) is the (camera|lens) (pointing|pointed|looking|aimed) [at]
(use|enable|start) the (lens|camera) [for a (moment|minute)]
(look|see|camera|view|camera view|live view)
(show|give) me (the camera|the view|the camera picture|a view|what the camera sees|what you see|what is there|what's there|what is in front|what you are seeing|the scene)
(open|start|turn on|switch on|activate|bring up|display) (the|my) (camera|camera picture|camera view|viewfinder|video)
(what|tell me what) (do|can) you see [there|here|in front of me|now]
what (is|can) the camera (seeing|see|showing|looking at)
(let me|i want to|can i) (see|look at|check) (the camera|what is there|what the camera sees|the picture from the camera|through the lens)
(have|take) a look [around|at (this|that|the {t})] [please]
look (around|ahead|over there|at (this|that|the {t}))
(put|show) (the view|the camera|the camera image|the picture) on (the|my) (screen|display|glasses)
what is (in view|in front of (me|us)|ahead)
(show|display) [me] (the|a) (live|current) (picture|image|view)
""",
"person": """
is (there anybody|there anyone|there someone|someone|somebody|anyone) (in|inside|under|on|by) (the|that|this) {t}
(how many|count the) (people|persons|men|visitors|guards) [are there|are in the room|do you see|can you see|are you seeing|in the picture]
is (someone|somebody|anyone|a person|a man) (coming|walking|running|approaching|moving) [towards|to|at|behind|near] [me|us|the {t}]
(see|check|look|find out|tell me) (if|whether) (anyone|someone|anybody|somebody) is (at|in|by|near|behind|on) the {t}
(can|do) you see (my friend|my brother|the guard|the driver|the suspect|a stranger|a child) [standing|sitting|waiting] [there|here|by the {t}]
(did|does|do) (someone|somebody|anyone|a person) (go|run|walk|come|move|pass) (by|past|away|in|out|towards me) [just now]
(any|do you see any) (humans|human|men|women|kids|soldiers|visitors|strangers|guards) [out there|around|there]
(let me know|tell me|say) (if|when) you (see|spot|notice) (a man|a person|someone|a woman|people)
(is|was) there (a person|anyone|anybody|someone|somebody|a man|a woman|a child|a human|people) [here|there|over there|in view|ahead|behind the {t}|near the {t}|around|in the room|in the dark|outside]
(do|can) you see (a person|anyone|anybody|someone|people|any people|a man|a woman|a guy|a human being|persons) [there|over there|near the {t}|ahead]
(find|spot|detect|look for|search for|scan for|check for) (people|a person|anyone|anybody|someone|humans|persons|intruders|a man|a woman) [here|around|near the {t}|in the area]
(anyone|anybody|someone|somebody|people) (there|here|around|in sight|in view|nearby|ahead|out there|at the {t}|home)
(is|are) (somebody|someone|anybody|anyone|people|they) (hiding|waiting|standing|sitting|moving|there|here|coming|following me|behind me|in the {t}|at the {t}|around)
(who|who is|who's) (is there|there|at the {t}|in front of me|in the {t}|around|that)
(are we|am i|are you sure i am) (alone|by myself|the only one here|being watched|being followed)
(is|are) the (place|room|street|building|area|corridor|yard|{t}) (empty|clear|deserted|clear of people|free of people)
(did|has|have) (you see|anyone|anybody|someone|somebody) (anyone|come in|passed|gone by|moved|walk by|people|entered|been here)
(tell|warn|alert) me (if|when) (someone|anyone|you see (a person|someone|people|anybody)|there is (a person|someone|anybody)) [comes|appears|there|is there]
(check|see|look|find out) (if|whether) (there is|there's|there are) (a person|someone|anybody|people|a man|a woman) [there|behind the {t}|near the {t}|by the {t}|at the {t}]
(any|how many) (person|people|humans|men|persons) [there|here|around|in front of me|near the {t}|in view|behind the {t}|do you see]
(person|people|humans|man|woman)
nobody (here|there|around)
""",
"find": """
is (something|anything) {c} (on|lying on|under|near|in|behind) the (floor|{t}|ground|street)
where did (i|we|you) (put|leave|see|lose) (the|my) {c} {t}
(find|locate|search|search for|look for|spot|detect|seek|hunt for) [me] (the|a|my|something|anything|some|an) {c} [{t}|one|thing|object|stuff] [here|please|in view|for me|over there]
(where is|where's|where are|where did i put|where did i leave) (the|my|that|something) {c} [{t}|one|thing]
(is|was) there (something|anything|a|any) {c} [{t}|thing|object] [here|there|in view|around|nearby|in the picture]
(do|can) you (see|find|spot|locate|detect) (something|anything|a|the|my|any) {c} [{t}|thing|one|object]
(show|point) me [to] (the|something|where the|my|a) {c} [{t}|one|thing] [is]
(find|spot|search) {c}
[any|anything] {c} [{t}|thing|things] (here|around|there|nearby|in sight)
(help me|i want to|i need to|can you help me) (find|look for|locate) (my|the|a|something) {c} [{t}|thing]
i (lost|can't find|am looking for|dropped) (my|the|a) {c} {t}
""",
"send": """
BASE (should|must|has to|ought to|will want to) (see|look at) (this|that|it|what is here)
(i want to|let me|i need to|can you|please) (show|send) BASE (this|a picture|a photo|what i see|what is here)
(send|transmit|forward|upload|share|submit|transfer|beam) (the|a|this|that|my) (photo|picture|image|pic|view|snapshot|shot|camera picture) [to BASE] [now|please]
(send|give|show|get|share|stream) BASE (a|the|this) (photo|picture|image|pic|view|snapshot)
(send|share|show|transmit) (this|what i see|what i am seeing|what's in front of me|what i am looking at|it|what the camera sees) (to|with) BASE
(show|let) BASE [see] (this|what i see|what is here|the scene|what i have here|my view|the view)
let BASE (see|look at|view|have a look at) (this|it|the scene|what i see|the {t})
(take|make|snap) (a|the) (photo|picture) and (send|forward|transmit) it [to BASE]
(i want|i need) BASE to see (this|what i see|it|the {t})
send [the] (photo|picture|image|pic|view)
BASE (should|must|needs to|wants to) (see|look at) (this|the picture|the {t})
""",
"report": """
(advise|inform|notify|warn|tell|alert|update) BASE [that] {m}
(advise|inform|let) BASE [know] {m}
report [to BASE] [that] {m}
[please|can you|could you] (tell|inform|notify|advise|alert|update|warn|radio|message|signal) BASE [that] {m}
(let|please let|can you let) BASE know [that] {m}
(send|make|file) (a report|a message|word|an update|a note) to BASE [that|saying|saying that|that says] {m}
(pass|pass it on|pass the word|relay|say|announce|communicate|mention) to BASE [that] {m}
(give|send) BASE (a message|an update|the message|word|a report) [that|saying] {m}
(report|radio|call) (in|back|to base) [that] {m}
BASE (should|needs to|must) know [that] {m}
(i want to|i need to|i'd like to) (report|tell BASE) [that] {m}
""",
"text": """
(text|sms|message) {n} [that|saying|and say|and say that|to say|with] {m}
[please|can you|could you] (text|message|tell|inform|notify) {n} [that] {m}
(send|write|shoot) (a text|a message|an sms|a text message|sms|text|word) to [the number] {n} [saying|that says|that|to say|and say] {m}
(send|write|shoot|give) {n} (a text|a message|an sms|a text message|a note) [saying|that says|that|to say] {m}
(let|please let) {n} know [that] {m}
(write|say|send|reply|respond|answer) [back] to {n} [that|saying] {m}
(tell|text|message) [the number|my friend at|the guy at] {n} [that] {m}
""",
"note": """
(add|make|create|write|start) (a|one) (memo|note|entry) {m}
to (remember|note) {m}
(note|remember|memo|note that|remember that|reminder|note to self|new note|quick note) {m}
[please|can you|could you] (note|remember|write down|jot down|record|take down|save|store|log|put down) [the note] [that] {m}
(take|make|write|save|add|create|leave|start) (a|a new|the|another) (note|memo|reminder) [that|saying|saying that|to self|about|to] {m}
(don't|do not|never) (forget|let me forget) [that] {m}
(remind me|remind me later) [that|to|about] {m}
(add|put|save|write|store) (to|in|into) (my|the) (notes|notebook|list|memo|to do list) [that] {m}
(keep|bear) [this] in (mind|memory) [that] {m}
(i must|i need to|i have to|i should|help me|i want to) remember [to|that] {m}
(write|jot|note|take|put) (this|that|it) down {m}
(remember|save|keep|record|note) (this|the following) [for (me|later)] {m}
for the record {m}
""",
"notes": """
(do|did) i (have|write|save|note) (anything|something) [written down|noted|down|saved|in my notes]
(read|say) (my|the|those) notes [out|loud|aloud|out loud|back] [to me]
(was|is|are) there (anything|something|any note|any notes) (in my notes|written down|i noted|from yesterday|about the {t})
(what|what's|what is|anything|something) (in|inside|on) (my|the) (notebook|notepad|notes|memo list)
(notes|my notes|all notes|the notes|memos|reminders|note list)
(show|read|list|open|display|tell|give|see|check|view|bring up|repeat) [me] (my|the|all|all my|all the|those|saved) (notes|memos|reminders|saved notes|note list|notebook) [please|again|to me|out loud]
(what|which) (notes|reminders|memos) (do i have|have i got|did i save|did i make|are there|have i taken|are saved)
what (did|have) i (write|written|note|noted|save|saved|write down|written down|noted down|jot down|record|tell you to remember|ask you to save) [down|earlier|today|before]
what (is|was|'s) (in|on) my (notes|memos|list|reminders|to do list)
(read|show|tell) me (what i (wrote|noted|saved|wrote down|recorded)|everything i (wrote|saved|asked you to remember))
(do i have|are there) (any|some) (notes|reminders|memos)
what (do|should|did) i (have to|need to|want to) remember
(remind me|tell me) what i (wrote|noted|wrote down|told you)
go through (my|the) (notes|list|reminders)
""",
"signal": """
(is|does) the (internet|network|connection|modem|signal|data) (work|working|on|up|connected|down) [here|now]
(signal|network|reception|coverage|connection|bars|5g|lte|mobile data|internet) [strength|status|quality|level]
(how|how's|how is) (good|strong|bad|fast|weak) is (the|my|our) (signal|network|reception|connection|internet|coverage|mobile signal|data connection)
(how is|how's|what is|what's|check|show|test|tell me) [me] (the|my|our) (signal|network|reception|connection|internet|coverage|signal strength|data connection|mobile data|ip address|phone signal)
(do|have) (i|we) (have|got) [a|any|enough|good] (signal|network|coverage|internet|service|connection|bars|data|5g) [here|now]
(is|are) (there|we|you|the glasses|the network|the modem|mobile data|the internet|the connection|the signal) (connected|online|a signal here|a network|on the network|up|down|ok|available|connected to the internet|any coverage here|weak|good)
(how many|show me the|number of) (bars|signal bars) [do i have|do we have|are there]
(which|what) (network|operator|carrier|provider) (am i on|are we on|is this|are we using)
(can|could) (you|we|i) (get online|reach the network|connect|connect to the internet) [here]
(did|have) (we|i|you) (lose|lost) (the|our) (signal|connection|network)
why (is|do i have) (the|my|no|such a bad) (signal|connection|network|internet|reception) [so (weak|slow|bad)|gone|here]
""",
"time": """
what time (do you have|have you got|is it|do we have|is it right now)
(give|tell) me the (time|date|day) [please|now]
is it (late|early|dark already|already late|time for lunch|morning already)
(what|which) (hour|hours) (is it|do we have)
(what's|what is|tell me) the (hour|exact hour|weekday|calendar date)
(got|have|do you have|have you got) the time
how late [is it|are we]
(time|clock|date|the time|today's date|time please|the date please)
(what|what's|what is) (the|today's|the current|the exact) (time|date|day) [now|today|please|right now]
what (time|day|date|month|year) is it [now|today|please]
(tell|show|give) me (the|the current|the exact) (time|date|day|clock) [please|now]
(do you|can you|could you) (know|tell me|have|say|give me) (the|what) (time|date|time it is|day it is|day)
(how|is it) (late|early|late is it already|already late|still early|midnight|noon|evening|after (six|noon|midnight)|monday|friday|sunday) [yet|now|already]
(check|look at|see) (the|your) (time|clock|date|watch)
which (day|date|month|day of the week) (is it|do we have|is today|have we got)
is (today|it) (monday|tuesday|wednesday|thursday|friday|saturday|sunday)
""",
"status": """
is (anything|something|everything) (broken|wrong|ok|okay|working|defective|damaged|working properly|in order|failing) [with you|in the system|with the glasses]
(are|do) all (systems|parts|sensors|functions) (work|working|ok|running|fine)
(run|do|start|perform) (a|the|your) (check|self check|full check|test|self test|diagnosis) [on yourself|on the system]
(how much|how many) (memory|storage|space|room|megabytes|gigabytes) (is|are|do i have|do we have|have i got) (free|left|available|used)
how (are you|is it) (holding up|coping|doing|performing)
(status|system|system status|diagnostics|self test|system check|health check|system info|device status)
(show|give|tell|check|display|run) [me] (the|your|a|a full) (status|system status|system|system check|diagnostics|self test|system information|health|state|test) [please|report|of the glasses|now]
(how|how's|how is) (are you|the system|everything|the device|your memory|the storage|the hardware|are the glasses) [doing|running|today|feeling|working]
(is|are) (everything|the system|all systems|the glasses|the device|your sensors|the sensor|the npu|the ai engine|the motion sensor) (ok|okay|fine|all right|working|running|good|in order|healthy|go|broken|normal)
(how much|show me the|check the|what is the) (memory|space|storage|free memory|free space|disk space|ram|storage space) [is left|do you have|is free|do we have|have we got|is available|left|remains|is used]
(what|which) (version|software|system|os|linux) (are you|is this|do you run|is running|are you running)
(how long|since when) have you been (on|up|awake|running|switched on)
(any|are there) (errors|problems|faults|issues|trouble) [with (you|the system|the device|the hardware)]
(test|check|examine|diagnose) (yourself|the hardware|the device|the system|your sensors|all systems|the glasses)
are you (ok|okay|all right|working|working properly|fine|healthy|broken)
(what's|what is) wrong with (you|the glasses|the device)
""",
"off": """
(okay|ok|well|so|right) [that's it|that's all|that is enough|we are done] (shut down|switch off|power off|turn off) [now]
(off|power off|shut down|shutdown|switch off|turn off|power down|poweroff) [now|please|the (glasses|system|device|computer)|everything|yourself|completely]
(turn|switch|power|shut) (yourself|the glasses|the device|the system|it all|everything|this thing) (off|down) [now|please]
(please|can you|could you|i want you to|you can|you may) (turn off|switch off|shut down|power off|turn yourself off|power down) [now]
(go to sleep|stop running|good night turn off|goodbye shut down|we are finished turn off|that's all switch off)
(i am|i'm|we are) (done|finished) [for today|for now] (turn off|switch off|shut down|power off|you can turn off)
(cut|kill|stop|turn off|end) (the power|power|the system|the session)
(time to|let's|you should) (shut down|switch off|power off|sleep|power down)
""",
"help": """
how (does|do) (this|this thing|it|these|the glasses) (work|function|operate)
i (need|want|could use) (help|some help|a little help|assistance|instructions) [here|please|with this|with the glasses]
(what|how) (should|must|can|do) i say [to (take a photo|make a note|send a message|start|see the camera|find someone)]
(what|which) (are|were) you (able|made|built|designed) (to do|for)
(what|which) (are|is) (the|my|your) (options|choices|commands|possibilities)
(help|commands|options|menu|instructions|help me|help please|i need help|manual)
what (can|could) (you|i|we) (do|say|ask|ask you|tell you|do with this|do with these glasses|help me with) [for me|here|exactly]
(show|give|tell|list|read) [me] (the|all|your|all the|all your) (commands|options|functions|abilities|features|instructions|possibilities|things you can do|things i can say)
how (do|does|can|should) (i|this|it|you|these glasses) (use you|work|use these glasses|talk to you|start|operate this|control you|use the glasses)
(what|which) (functions|features|things|options|words|abilities|skills) (do you have|can you do|do you know|are there|do you understand|can i use|can i say)
(explain|teach me|tell me|show me) (how (this works|to use you|it works|to use this|you work)|what you can do|what to say|what i can say)
i (don't|do not) (know|understand) (how (this works|to use this|to use you)|what to (do|say|ask)|this|the commands)
(give|show) me (some|a few) (examples|ideas|tips|hints) [of what (you can do|to say)]
""",
"none": """
(i|we|he|she|they) (saw|bought|found|lost|have|had|like|sold|wore|painted) (a|the|my|some) {c} {t} [yesterday|last week|today|once|again]
(my|the|his|her) (favourite|favorite|new|old) (colour|color|{t}|shirt) is {c}
(the|this) (weather|day|food|sky|music|view|room) is (nice|great|bad|awful|beautiful|cold|lovely|warm|terrible) [today|here|now|again]
(what|which) (colour|color|size|brand|kind) is (the|this|my|that) {t}
(film|record|make|shoot|start) a (video|movie|clip|film)
(call|phone|ring) (the police|the fire department|nine one one|security|emergency|someone)
(what|when|where) (time|day) (does|do|did) (the shop|the train|the bank|the match|the bus|school) (open|close|leave|start|arrive|end)
(call|phone|ring|dial) (my|the) (mother|father|sister|brother|office|bank|school|doctor|wife|son)
(good|have a nice|have a good) (morning|evening|afternoon|day|night|weekend)
(is|are) (this|these|that|the) (mushroom|berry|fish|animal|plant|snake|food|water|flower|medicine) (safe|good to eat|edible|dangerous|poisonous|fresh|rare)
(play|stop|pause) (music|the music|a song|the radio|some jazz|the video|a film|the podcast|my playlist)
(what|who|where|when|why) (is|was|are|were) (the president|the king|gravity|love|a black hole|the biggest city|the largest ocean|einstein|the war|paris|dinosaurs|the inventor of the telephone|the capital of (spain|india|japan|peru))
(how) (far|big|old|heavy|hot|deep|tall) is (the sun|the moon|mars|an elephant|the eiffel tower|the ocean|a whale|london|a car)
(what is|how much is|calculate) (two|three|twelve|nine|a hundred) (plus|times|minus|divided by) (five|six|seven|ten)
(call|phone|ring|dial|video call) (my (mother|wife|brother|boss|husband|friend|doctor)|john|anna|a taxi|the police|an ambulance|home)
(open|close|lock|unlock) the (door|window|garage|gate|car|browser|calculator|app store|front door)
(turn|switch) (on|off) (the (light|lights|tv|heating|radio|fan|oven|air conditioning|torch|kitchen light)|bluetooth|the music)
(turn|make|set) (the|it) (volume|brightness|temperature|louder|quieter|warmer|heating) (up|down|higher|lower|to twenty)
(set|start|cancel|stop) (a|an|the) (timer|alarm|stopwatch) [for (ten minutes|seven|tomorrow|an hour)]
(take me|navigate|directions|guide me|show me the way|how do i get) (to|home) (the hospital|the airport|the station|school|work|the nearest shop|the hotel)
(will it|is it going to|does it) (rain|snow|be sunny|be hot) (today|tomorrow|this week|on friday)
(translate|say|spell) (hello|thank you|this|goodbye|water|bicycle|this sentence) [in|into|to] (german|french|hindi|spanish|chinese)
(tell|read|sing|write) me (a story|a joke|the news|a poem|a song|something funny|my email|the headlines|my horoscope)
(buy|order|book|reserve|find me) (a pizza|some milk|a flight|a hotel|a ticket|flowers|new shoes|a table|a good restaurant)
(hello|hi|hey|thanks|thank you|good morning|good night|goodbye|bye|how do you do|nice to meet you|well done|sorry|never mind|okay|wow)
(i|we|they|she|he) (like|love|hate|saw|want|have|had|need|eat|bought|went to) (coffee|dogs|a new car|the beach|football|a sandwich|my job|the cinema|breakfast|a holiday|you|school)
(the|my|this|that) {t} (is|was|looks) (nice|broken|very big|too small|expensive|beautiful|old|here|mine|lovely|cold)
(why|how) (do|does|did) (birds fly|it work|the sky look blue|cats purr|people sleep|a plane fly|you cook rice|i fix a tap|i tie a tie|i lose weight)
(what do you think about|tell me about|explain|what does|define) (politics|quantum physics|history|football|the economy|love|art|recursion|democracy)
(start|open|launch|install|close|delete|update) (the|an|my) (app|game|browser|email|calendar|maps|contacts|file|messages)
(delete|erase|remove|clear) (my|the|all) (notes|photos|note|pictures|last note|files|everything)
(record|start|stop) (a video|filming|recording|the video|video|audio)
(who are you|what is your name|who made you|are you a robot|are you human|how old are you|do you like me|are you real)
(zoom in|zoom out|go back|next|previous|stop|again|scroll down|repeat that|louder)
(mm|uh|hmm|bla bla bla|testing one two three|yeah well you know|so anyway|and then|the the|what|really)
"""}
THINGS = "car house door gate dog cat bag tree sign box wall bridge road tower truck fence window building boat bike shop bench table chair phone key ball cup bottle jacket hat shirt shoe helmet book flower lamp street garden river field van bus machine tool pump cable pipe panel roof corner stairs tent suitcase umbrella pen screen monkey horse sheep wheel engine train plane drone engine room entrance exit garage parking lot".split()
COLOURS = "red green blue yellow".split()
S = "the dog,my car,the gate,the north door,our truck,the engine,the pump,the water,the road,a tree,the package,the client,the driver,the train,everything,the area,the power,the bridge,someone,the alarm,the house,the kids,maria,john,the boss,dinner,the key,the meeting,the ladder,the window,room twelve,the second floor,the patient,the van,the team,the fuel,the battery,the boat,the visitor".split(",")
V = "is broken,is open,is closed,is late,has arrived,is on fire,looks fine,is all clear,needs repair,is leaking,has left,is ready,is blocked,is under the table,is on the roof,was stolen,is cancelled,starts at nine,ends at half past four,is moved to friday,is safe,does not work,costs forty dollars,is waiting outside,has fallen on the road,is almost empty,is full,is off,is at the station,went home,is in the blue box,is on the way,looks suspicious,is damaged,can wait until tomorrow,is behind the building".split(",")
FIRST = "i am late,i am at the hotel,i am fine,i need help,i will call later,i found the bag,i can not come,we are at the gate,we need two more people,we are leaving,all quiet,all clear at gate two,no change,nothing to see here,see you tomorrow,please call me,call me when you can,thank you for the food,good luck,happy new year,on my way,i love you,what time do we meet,are you coming,how are you,can you pick me up,where is the key,do not wait for me,we have two injured,there is smoke in the hall,there are three cars outside,suspect seen near the river,i am starting my round now,i finished the work,it is raining,send more water,bring the ladder,meet me at the station,i miss you,yes that is fine,sorry i can not talk now".split(",")
TODO = "buy milk,call the plumber,call mum,feed the cat,water the plants,close the windows,pay the rent,lock the door,check the oil,bring the camera,take the medicine,charge the phone,fix the bike,pick up the kids,send the invoice,order new filters,clean the lens,book the flight,ask peter about the key,return the book,check the fuse on the second floor,buy bread and eggs,visit grandma on sunday,the code is four seven one,the wifi password is on the wall,serial number nine nine two,change the tyre,meet anna at ten,empty the bin,look at the photo of the pump".split(",")

R = random.Random(1)
def pick(p):
    """One random reading of a pattern."""
    out, i = "", 0
    def group(i, end):                      # the alternatives up to the closing bracket
        alts, cur, depth = [], "", 0
        while True:
            c = p[i]
            if c in "([": depth += 1
            if c == end and not depth: return alts + [cur], i
            if c in ")]": depth -= 1
            if c == "|" and not depth: alts.append(cur); cur = ""
            else: cur += c
            i += 1
    while i < len(p):
        if p[i] in "([":
            a, j = group(i + 1, ")" if p[i] == "(" else "]")
            if p[i] == "(" or R.random() < .45: out += pick(R.choice(a))
            i = j
        else: out += p[i]
        i += 1
    return " ".join(out.split())

EXTRA = []                                  # sentences of others (train.py), so that a message can be about anything
def message(kind):
    r = R.random()
    if EXTRA and r < .5:
        w = R.choice(EXTRA); i = R.randrange(max(1, len(w) - 2)) if R.random() < .3 else 0
        return " ".join(w[i:i + R.choice([2, 3, 4, 5, 6, 7, 8, 10, 14])])
    r = R.random()
    if kind == "note" and r < .55: m = R.choice(TODO)
    elif r < .7: m = R.choice(S) + " " + R.choice(V)
    else: m = R.choice(FIRST)
    if R.random() < .15: m += " " + R.choice(["and", "because", "so", "but"]) + " " + R.choice([R.choice(S) + " " + R.choice(V), R.choice(FIRST)])
    if R.random() < .1: m = R.choice(TODO + FIRST)
    return m

def number():
    return R.choice(["", "", "+", "+1", "+44", "+91"]) + "".join(R.choice("0123456789") for _ in range(R.choice([3, 5, 7, 8, 10])))

PATTERNS = {k: [l.replace("BASE", BASE) for l in v.strip().split("\n")] for k, v in P.items()}
BEFORE = ["please", "hey aurora", "aurora", "ok", "hey", "uh", "um", "so", "can you", "could you please", "i want you to", "now", "quickly", "ok now", "well"]
AFTER = ["please", "now", "right now", "thanks", "for me", "quickly", "again", "aurora", "then"]

def sentence(intent):
    """(words, first and last word of the message, or None)"""
    t = pick(R.choice(PATTERNS[intent]))
    t = re.sub(r"\{t\}", lambda _: R.choice(THINGS), t)
    t = re.sub(r"\{c\}", lambda _: R.choice(COLOURS), t).replace("{n}", number())
    pre, _, post = t.partition("{m}")
    if "{m}" not in t:
        if R.random() < .2: t = R.choice(BEFORE) + " " + t
        if R.random() < .15: t += " " + R.choice(AFTER)
        return t.split(), None
    a, m, z = pre.split(), message(intent).split(), post.split()
    if R.random() < .12: a = R.choice(BEFORE).split() + a
    return a + m + z, (len(a), len(a) + len(m) - 1)

LETTERS = "abcdefghijklmnopqrstuvwxyz"
def typo(w):
    if len(w) < 4 or not w.isalpha(): return w
    i, k = R.randrange(len(w) - 1), R.randrange(4)
    return (w[:i] + w[i+1:] if k == 0 else w[:i] + w[i+1] + w[i] + w[i+2:] if k == 1
            else w[:i] + w[i] + w[i:] if k == 2 else w[:i] + R.choice(LETTERS) + w[i+1:])

SKIP = {"yes", "no", "maybe", "cancel", "repeat", "todo_list_update", "todo_list", "calendar", "shopping_list_update"}
def clinc(path, part):
    """Sentences of CLINC150 that fit one of our intents, and all others as "none"."""
    d, out = json.load(open(path)), []
    for t, i in d[part]:
        if i in SKIP: continue
        k = {"text": "text", "what_can_i_ask_you": "help", "reminder": "notes"}.get(i, "none")
        if i in ("time", "date"):
            if re.search(r"\b(in|zone|timezone|tomorrow|tomorrow's|from|for|after|ago|will)\b", t): continue
            k = "time"
        if i == "reminder_update":
            if not re.match(r"(please )?remind me to ", t): continue
            k = "note"
        out.append((t, k))
    return out + [(t, "none") for t, _ in d["oos_" + part]]

def words(line):
    """The same splitting as in lang.c: letters, digits, ' and + make words, in small letters."""
    return [w for w in re.split(r"[^a-z0-9'+]+", line.lower()) if w.strip("'")]

if __name__ == "__main__":
    for k in INTENTS:
        for _ in range(4): print(k, *sentence(k))
