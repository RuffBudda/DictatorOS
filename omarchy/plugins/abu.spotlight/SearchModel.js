const sourceOrder = ["calculator", "weather", "app", "command", "ask", "web"]
const sourceLimit = 6
// Ways out when nothing on this computer matches.
const fallbacks = ["ask", "web"]

function matchQuality(name, needle) {
  const label = String(name || "").toLowerCase()
  if (label === needle) return 0
  if (label.startsWith(needle)) return 1
  if (label.includes(needle)) return 2
  return -1
}

function mergeResults(query, rows) {
  const needle = query.trim().toLowerCase()
  if (!needle) return []

  const ranked = []
  for (const row of rows) {
    const source = sourceOrder.indexOf(row.kind)
    let quality = matchQuality(row.name, needle)
    if (row.kind === "calculator" || row.kind === "weather") quality = -1
    else if (fallbacks.includes(row.kind)) quality = 4
    else if (quality < 0 && row.matched) quality = 3
    else if (quality < 0) continue
    ranked.push({ row, source, quality })
  }
  // Closest matches first (exact name, starts with, contains), apps before
  // settings, and each of those groups in alphabetical order.
  ranked.sort((a, b) => a.quality - b.quality || a.source - b.source
    || String(a.row.name).localeCompare(String(b.row.name)))

  const counts = {}
  const ids = new Set()
  const result = []
  for (const { row } of ranked) {
    const count = counts[row.kind] || 0
    if (count >= sourceLimit || ids.has(row.id)) continue
    if (fallbacks.includes(row.kind) && result.some(({ kind }) => kind !== "weather" && !fallbacks.includes(kind))) continue
    counts[row.kind] = count + 1
    ids.add(row.id)
    result.push(row)
  }
  return result
}

// Limit calculator input to numbers, these functions and known physical units.
// Qalculate otherwise treats unknown words as products of single-letter units.
const functionNames = /(?:sqrt|cbrt|abs|sin|cos|tan|asin|acos|atan|sinh|cosh|tanh|log|ln|exp|floor|ceil|round|factorial|min|max)(?=\s*\()/
const functionsPattern = new RegExp(functionNames.source, "gi")
const unitNames = /^(?:[kcmµun]?(?:m|g|s|l|L|Pa|Hz|W|J|N|A|V)|[KMGTP]i?B|B|b|in|ft|yd|mi|nmi|oz|lbs?|st|t|gal|qt|pt|cup|tbsp|tsp|ha|acre|bar|atm|psi|mph|kph|knot|sec|min|h|hr|ms|day|wk|yr|rad|deg|°|°?[CF]|K|celsius|fahrenheit|kelvin|inch(?:es)?|foot|feet|yards?|miles?|(?:kilo|centi|milli)?met(?:er|re)s?|(?:kilo|milli)?grams?|pounds?|ounces?|(?:milli)?lit(?:er|re)s?|gallons?|quarts?|pints?|seconds?|minutes?|hours?|days?|weeks?|years?|degrees?|radians?|bytes?|bits?)$/
const number = "(?:\\d+(?:[.,]\\d+)?|[.,]\\d+)(?:e[+-]?\\d+)?"
const conversionAmount = new RegExp("^([+-]?" + number + ")\\s*(.+)$", "i")
const numberPattern = new RegExp(number, "gi")

function normalizeUnit(input) {
  const unit = input.trim().replace(/\s*([/*^·])\s*/g, "$1")
  const parts = unit.split(/\s+|[/*·]/)
  if (!parts.every(part => unitNames.test(part.replace(/(?:\^[-+]?\d+|[²³])$/, "")))) return ""
  return unit.replace(/^[CF]$/, temperature => "°" + temperature)
}

function calculatorExpression(query) {
  const text = query.trim().replace(/−/g, "-").replace(/×/g, "*").replace(/÷/g, "/")
  if (text.length > 160 || !/\d/.test(text) || /^(?:\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[-/]\d{1,2}[-/]\d{4})$/.test(text))
    return ""

  const conversion = /^(.+)\s+to\s+(.+)$/i.exec(text) || /^(.+)\s+in\s+(.+)$/i.exec(text)
  if (conversion) {
    const source = conversionAmount.exec(conversion[1])
    const from = source ? normalizeUnit(source[2]) : ""
    const to = normalizeUnit(conversion[2])
    return from && to ? source[1] + " " + from + " to -" + to : ""
  }

  const expression = text.replace(/%\s+of\s+/gi, "% * ")
  const tokens = expression.replace(numberPattern, "1").replace(functionsPattern, "")
    .replace(/\bpi\b|π/gi, "1")
  const hasOperation = /[*/^%+!-]/.test(tokens.replace(/^\s*[+-]/, "")) || functionNames.test(expression.toLowerCase())
  if (!hasOperation || !/^[\d\s.()+*/%^!,°-]+$/.test(tokens) || /[+*/^,-]\s*$/.test(tokens))
    return ""

  let depth = 0
  for (const token of tokens) {
    if (token === "(") depth++
    if (token === ")" && --depth < 0) return ""
  }
  return depth === 0 && !/\(\s*\)|[+*/^,-]\s*\)/.test(tokens) ? expression : ""
}

function calculatorAnswer(output, expression) {
  const answer = output.trim()
  const comparable = value => value.replace(/[\s()]/g, "").replace(/−/g, "-")
  if (!answer || answer.length > 256 || !/[0-9]/.test(answer) || /[\r\n]/.test(answer)
      || /(?:error|aborted|undefined|timed out)|\/\s*[+−-]?0(?:[.,]0+)?(?![\d.,])/i.test(answer)
      || comparable(answer) === comparable(expression)) return ""
  return answer
}

// The place a question about the current weather names, homeCity when it names
// none, or "" when it is not such a question. Forecasts are left to Claude.
// (Quickshell's engine has no \p{L} in patterns, so this lists what to refuse.)
function weatherPlace(query, homeCity) {
  const text = query.toLowerCase().replace(/[’]/g, "'").replace(/[?!.,]+/g, " ").trim()
  if (!/\bweather\b/.test(text)
      || /\b(?:tomorrow|tonight|yesterday|week|weekend|next|last|forecast|will|why|proof|app|news)\b/.test(text)) return ""
  const place = text.replace(/\b(?:what's|whats|what|how's|hows|how|is|the|weather|like|right|now|today|current|currently|outside|here|show|me|check|in|at|for)\b/g, " ")
    .replace(/\s+/g, " ").trim()
  if (!place) return homeCity
  if (place.split(" ").length > 3 || /[\d<>=&#/\\:;"()[\]{}|@$%^*+_~`]/.test(place) || /\b(?:to|and|or|a|an)\b/.test(place)) return ""
  return place.split(" ").map(word => word.charAt(0).toUpperCase() + word.slice(1)).join(" ")
}

function parsePlace(output) {
  try {
    const place = JSON.parse(output).results?.[0]
    if (!place || !Number.isFinite(place.latitude) || !Number.isFinite(place.longitude)) return null
    const name = [place.name, place.country].filter((part, index, all) => part && all.indexOf(part) === index)
    return { name: name.join(", ").slice(0, 80), latitude: place.latitude, longitude: place.longitude }
  } catch (error) {
    return null
  }
}

function skyFor(code) {
  if (code === 0) return "Clear"
  if (code <= 2) return "Partly cloudy"
  if (code === 3) return "Overcast"
  if (code === 45 || code === 48) return "Fog"
  if (code >= 51 && code <= 57) return "Drizzle"
  if (code >= 61 && code <= 67) return "Rain"
  if (code >= 71 && code <= 77) return "Snow"
  if (code >= 80 && code <= 82) return "Showers"
  if (code === 85 || code === 86) return "Snow showers"
  if (code >= 95) return "Thunderstorm"
  return ""
}

function weatherAnswer(output, placeName) {
  try {
    const now = JSON.parse(output).current
    const values = [now.temperature_2m, now.apparent_temperature, now.relative_humidity_2m, now.wind_speed_10m]
    if (!values.every(Number.isFinite)) return ""
    const [heat, feels, humidity, wind] = values.map(Math.round)
    const sky = skyFor(now.weather_code)
    return `${heat}°C${sky ? ", " + sky.toLowerCase() : ""} in ${placeName}\n`
      + `Feels like ${feels}°C · Humidity ${humidity}% · Wind ${wind} km/h`
  } catch (error) {
    return ""
  }
}

// Claude is told to use plain text; drop the marks that slip through.
function plainAnswer(output) {
  return output.trim().replace(/\*\*|^#+\s+/gm, "").replace(/\[([^\]]+)\]\([^)]*\)/g, "$1").slice(0, 2000)
}

// What one line of Claude's stream-json output means: a new message, more text,
// or the final result. Null for everything else.
function streamEvent(line) {
  try {
    const entry = JSON.parse(line)
    if (entry.type === "result") return { done: true, text: entry.is_error ? "" : String(entry.result || "") }
    if (entry.type !== "stream_event") return null
    if (entry.event.type === "message_start") return { start: true }
    const delta = entry.event.delta
    return delta?.type === "text_delta" ? { more: String(delta.text) } : null
  } catch (error) {
    return null
  }
}

// Each question starts a fresh Claude, so a reply carries the turns before it.
function claudePrompt(history, question) {
  const turns = history.map(turn => "Question: " + turn.question + "\nYour answer: " + turn.text + "\n\n").join("")
  return (turns ? "The conversation so far:\n\n" + turns + "Now answer this reply.\n" : "") + "Question: " + question
}

// Claude answers with this word alone when it needs the web first.
const searchWord = "SEARCH"
function wantsSearch(text) { return /^\W*SEARCH\W*$/.test(text) }
function maybeSearch(text) { return searchWord.startsWith(text.trim()) || wantsSearch(text) }

// Where the next word ends, for revealing an answer word by word. The last word
// waits until the answer is complete, since more of it may still arrive.
function nextWord(text, from, complete) {
  const word = text.slice(from).match(/^\s*\S+/)
  const end = word ? from + word[0].length : text.length
  return end < text.length || complete ? end : from
}

if (typeof module !== "undefined")
  module.exports = { mergeResults, calculatorExpression, calculatorAnswer, weatherPlace, parsePlace, weatherAnswer, plainAnswer, streamEvent, claudePrompt, wantsSearch, maybeSearch, nextWord }
