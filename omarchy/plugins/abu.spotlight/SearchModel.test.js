const assert = require("node:assert/strict")
const test = require("node:test")
const Search = require("./SearchModel.js")

function row(kind, name, matched = false) {
  return { id: kind + ":" + name, kind, name, matched }
}

test("ranks exact, prefix, substring, then secondary matches, apps before settings", () => {
  const rows = [row("command", "Edit"), row("app", "Kate", true), row("app", "Text Editor"),
    row("app", "Edit"), row("app", "Editor"), row("app", "Unrelated"), row("calculator", "42")]
  assert.deepEqual(Search.mergeResults("  EDIT ", rows).map(item => item.id),
    ["calculator:42", "app:Edit", "command:Edit", "app:Editor", "app:Text Editor", "app:Kate"])
})

test("lists equally good matches alphabetically, whatever order they arrive in", () => {
  const rows = [row("command", "Claude setup"), row("app", "Claude WO"), row("app", "claude Code PE"), row("app", "My Claude"), row("app", "Claude PE")]
  assert.deepEqual(Search.mergeResults("claud", rows).map(item => item.name),
    ["claude Code PE", "Claude PE", "Claude WO", "Claude setup", "My Claude"])
})

test("offers the web only when nothing else matches", () => {
  const web = row("web", "kate")
  assert.deepEqual(Search.mergeResults("kate", [web, row("app", "Kate")]).map(item => item.kind), ["app"])
  assert.deepEqual(Search.mergeResults("kate", [web, row("app", "Other")]).map(item => item.kind), ["web"])
})

test("offers Claude before the web, and weather above both", () => {
  const rows = [row("web", "x weather"), row("ask", "x weather"), row("weather", "X")]
  assert.deepEqual(Search.mergeResults("x weather", rows).map(item => item.kind), ["weather", "ask", "web"])
  assert.deepEqual(Search.mergeResults("x weather", rows.concat(row("app", "X Weather"))).map(item => item.kind), ["weather", "app"])
})

test("recognizes questions about the current weather", () => {
  const cases = { "what is the weather?": "Dubai", "weather": "Dubai", "What’s the weather like in abu dhabi today?": "Abu Dhabi",
    "london weather": "London", "weather são paulo": "São Paulo", "weather tomorrow": "", "will the weather hold": "",
    "how to weather steel": "", "whether to go": "", "weather app": "", "weather <img src=x>": "" }
  for (const [query, place] of Object.entries(cases)) assert.equal(Search.weatherPlace(query, "Dubai"), place, query)
})

test("reads weather replies and rejects broken ones", () => {
  const place = Search.parsePlace('{"results":[{"name":"Dubai","country":"United Arab Emirates","latitude":25.1,"longitude":55.3}]}')
  assert.equal(place.name, "Dubai, United Arab Emirates")
  assert.equal(Search.parsePlace("{}"), null)
  assert.equal(Search.parsePlace("<html>"), null)
  const now = { temperature_2m: 21.6, apparent_temperature: 19.4, relative_humidity_2m: 40, weather_code: 0, wind_speed_10m: 10.1 }
  assert.equal(Search.weatherAnswer(JSON.stringify({ current: now }), "Dubai"),
    "22°C, clear in Dubai\nFeels like 19°C · Humidity 40% · Wind 10 km/h")
  assert.equal(Search.weatherAnswer('{"current":{}}', "Dubai"), "")
  assert.equal(Search.weatherAnswer("oops", "Dubai"), "")
})

test("strips markdown from answers", () => {
  assert.equal(Search.plainAnswer("# Hi\n**Bold** [site](https://x.test)\n"), "Hi\nBold site")
})

test("reads Claude's stream and its request for the web", () => {
  const event = event => Search.streamEvent(JSON.stringify({ type: "stream_event", event }))
  assert.deepEqual(event({ type: "message_start" }), { start: true })
  assert.deepEqual(event({ type: "content_block_delta", delta: { type: "text_delta", text: "Hi" } }), { more: "Hi" })
  assert.equal(event({ type: "content_block_delta", delta: { type: "thinking_delta", thinking: "x" } }), null)
  assert.deepEqual(Search.streamEvent('{"type":"result","result":"Hi"}'), { done: true, text: "Hi" })
  assert.deepEqual(Search.streamEvent('{"type":"result","is_error":true,"result":"limit"}'), { done: true, text: "" })
  assert.equal(Search.streamEvent("not json"), null)
  assert.ok(Search.wantsSearch("SEARCH.") && !Search.wantsSearch("Search engines index pages"))
  assert.ok(Search.maybeSearch("SEA") && !Search.maybeSearch("Sea"))
})

test("a reply carries the earlier turns", () => {
  assert.equal(Search.claudePrompt([], "-x?"), "Question: -x?")
  const prompt = Search.claudePrompt([{ question: "Who?", text: "Ada." }], "Born when?")
  assert.ok(prompt.includes("Who?") && prompt.includes("Ada.") && prompt.endsWith("Question: Born when?"))
})

test("caps each source and removes duplicate IDs", () => {
  const many = Array.from({ length: 30 }, (_, index) => row("app", "Notes " + index))
  assert.equal(Search.mergeResults("notes", many.concat(many)).length, 6)
})

test("an empty query returns no results", () => {
  assert.deepEqual(Search.mergeResults("  ", [row("calculator", "3"), row("web", " ")]), [])
})

test("recognizes arithmetic, functions, percentages, and physical unit conversions", () => {
  const cases = {
    "2 + 2": "2 + 2", "-2+3": "-2+3", "2×3": "2*3", "sqrt(81)": "sqrt(81)",
    "sin(30°)": "sin(30°)", "2e-4 * 3": "2e-4 * 3", "5!": "5!",
    "15% of 80": "15% * 80", "5 km to miles": "5 km to -miles",
    "5 in to cm": "5 in to -cm", "2 cm in in": "2 cm to -in",
    "20 C to F": "20 °C to -°F", "270 K in C": "270 K to -°C",
    "60 km/h to mph": "60 km/h to -mph"
  }
  for (const [input, expected] of Object.entries(cases))
    assert.equal(Search.calculatorExpression(input), expected, input)
})

test("ignores dates, ordinary searches, incomplete expressions, unknown units, and currencies", () => {
  for (const input of ["", "4", "-4", "2e-4", "Spotlight", "Firefox 143", "2026-12-23",
    "2026/12/23", "23/12/2026", "foo+2", "2+", "2 + sqrt(", "2 * ()", "2 + (3+)",
    "5 km to nowhere", "5 blah to m", "9 USD to AED", "1 euro in pounds", "$10 + $5", "5 € to GBP",
    "<img src=x>", "-exrates", '2 + "x"'])
    assert.equal(Search.calculatorExpression(input), "", input)
})

test("rejects echoed, invalid, or timed-out answers", () => {
  assert.equal(Search.calculatorAnswer("1 / 0\n", "1/0"), "")
  assert.equal(Search.calculatorAnswer("2 / 0\n", "2/0.0"), "")
  assert.equal(Search.calculatorAnswer("sqrt(9)\n", "sqrt(9)"), "")
  assert.equal(Search.calculatorAnswer("error\n3", "2+1"), "")
  assert.equal(Search.calculatorAnswer("3.106855961 mi\n", "5 km to -miles"), "3.106855961 mi")
  assert.equal(Search.calculatorAnswer("0.5\n", "sin(30°)"), "0.5")
})


test("reveals whole words, holding back one that may still be arriving", () => {
  assert.equal(Search.nextWord("The sky is", 0, false), 3)
  assert.equal(Search.nextWord("The sky is", 3, false), 7)
  assert.equal(Search.nextWord("The sky is", 7, false), 7)
  assert.equal(Search.nextWord("The sky is", 7, true), 10)
  assert.equal(Search.nextWord("Hi ", 2, true), 3)
  assert.equal(Search.nextWord("", 0, true), 0)
  assert.equal(Search.nextWord("short", 20, true), 5)
})
