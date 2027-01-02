# Conversations for apps

Aurora OS is a conversation, and an app is a part of it. The wearer never opens an app. They say "add milk to
my shopping list" or "let's play a quiz", and Aurora brings in the app that can do it. Your app does not need
to recognise speech, understand sentences or speak: Aurora OS does all of that, on the glasses.

What you write is a folder with two files:

| File | What it is |
| --- | --- |
| `app.json` | what your app can do, and how people ask for it |
| `run` | a program, or a shell script, that does it |

## A first app

`hello/app.json`

```json
{
  "schemaVersion": 1,
  "appId": "org.example.hello",
  "appName": "Hello",
  "capabilities": [
    {
      "id": "org.example.hello.greet",
      "title": "greet a friend",
      "description": "Says hello to a friend of the wearer.",
      "params": [{ "name": "friend", "ask": "Who shall I greet?" }],
      "risk": "read",
      "examples": ["greet {friend}", "say hello to {friend}", "greet someone"]
    }
  ]
}
```

`hello/run`

```sh
#!/bin/sh
while read -r word name value; do
	case "$word" in
	with) friend="$value" ;;
	go)   break ;;
	esac
done
echo "say Hello $friend, nice to see you."
echo "ask Did they wave back?"
read -r answer rest
if [ "$answer" = yes ]; then echo "say Lovely."; else echo "say Maybe next time."; fi
```

Now this works:

> **Wearer:** Aurora, greet someone
> **Aurora:** Who shall I greet?
> **Wearer:** my neighbour Anna
> **Aurora:** Hello my neighbour Anna, nice to see you. Did they wave back?
> **Wearer:** yes she did
> **Aurora:** Lovely.

## What Aurora OS does for you

* **Understands free wording.** Give 5 to 12 examples for each thing your app can do. Aurora compares the
  meaning, so "could you put some eggs on my list" fits "add {item} to the list" as well. If it is not sure, it asks.
* **Asks for what is missing.** Each blank (`params`) has a question in `ask`. Your program starts only when all
  blanks are filled. A blank can be free text, a number (`"type": "integer"`) or a choice (`"enum": ["small", "large"]`).
  `"required": false` leaves it out if it was not said.
* **Gets the "yes".** `"risk": "sensitive"` is for everything that costs money or leaves the glasses. Aurora reads
  `confirm` with the blanks filled in and waits for a clear yes. Use `act` for changes on the glasses, `read` for looking things up.
  If `risk` has any other value, Aurora asks.
* **Lets the wearer leave.** "Never mind" or "stop" ends your app at any time.

## The talk between Aurora OS and your program

One line of text each, in both directions. Your program reads from its input and writes to its output.

| To your program | |
| --- | --- |
| `do NAME` | which of your capabilities, the last part of its `id` |
| `with BLANK VALUE` | one line for each filled blank |
| `go` | that was all, start |
| `yes`, `no` | the wearer answered your question that way |
| `heard TEXT` | the wearer answered something else |
| `stop` | the wearer wants out; end now |

| From your program | |
| --- | --- |
| `say TEXT` | shown and spoken |
| `show TEXT` | only shown, for what nobody wants to listen to |
| `expect A,B,C` | words that the next answer may hold, so that they are heard better |
| `ask TEXT` | shown and spoken, then Aurora listens; the answer comes as the next line |

When your program ends, the talk goes back to Aurora. In a language that collects its output, such as C, flush
after each line. Aurora waits 10 seconds for your next line.

## Rules

* Your app runs as a user of its own. It can write only in the folder `$APP_DATA`, which stays when the
  glasses are switched off. Notes, contacts and messages of the wearer are closed to it.
* It may use up to 24 MB of memory.
* It can not take over what belongs to Aurora: messages, reports, photos for the command centre and switching off always go to Aurora first.
* The camera, the modem and the AI engine are closed to it. **The network is not limited yet**, so an app could
  send what the wearer tells it. Install only apps that you trust.
* Programs are for 64-bit RISC-V Linux, linked statically. Shell scripts run as they are (BusyBox `ash`).

`app.json` is the same file as `aurora-capabilities.json` of the [app SDK for Android](../../../os/sdk-spec/aurora-capabilities.schema.json),
with `ask` added.

## Trying it

Put your folder into the folder `apps` of the emulator and press "Reload apps" on the page. Mistakes in
`app.json` are named in the Terminal window. On the glasses, apps are in `/data/apps`.

Three examples to copy from are in [`sw/apps`](../sw/apps): a shopping list, a quiz, and a taxi that books nothing
but shows blanks and the "yes".

## Speaking well

* Keep it to one or two short sentences. People listen, they do not read.
* End with a question only if you wait for an answer.
* Repeat what you understood: "Okay, bread. What else?"
* Accept more than yes and no: `heard got it` is a yes in a shop.
