import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import string_width

type Formatting {
  Formatting(
    /// The cost of using this formatting, the lower the better the formatting
    /// is.
    cost: Cost,
    /// How many words of the original text were excluded when coming up with
    /// this formatting.
    /// The algorithms proceeds by formatting bigger and bigger chunks of text,
    /// at the end we only want to pick a formatting that has 0 excluded words.
    excluded_words: Int,
    /// The formatted lines, from last to first.
    /// This is to make it efficient to build new formattings, it will be
    /// reversed just once when consuming the final (best) formatting.
    reversed_lines: List(Line),
  )
}

/// A formatted line.
///
type Line {
  Line(
    /// The words making up this line, from first to last.
    words: List(Word),
    /// How wide the line is.
    width: Int,
    /// The cost of keeping this individual line in the final solution.
    cost: Cost,
  )
}

/// The cost associated with a formatting, it defines how desirable a formatting
/// is. The lower the cost, the better the formatting.
pub type Cost {
  Infinite
  Finite(cost: Int)
}

pub fn format(string: String, limit: Int) -> String {
  let max_words = float.ceiling(int.to_float(limit) /. 2.0) |> float.truncate
  let words =
    string.split(string, on: " ")
    |> list.map(fn(word) { Word(content: word, width: string_width.line(word)) })
    |> list.reverse

  case format_loop(words, limit, max_words, 0, True, dict.new()).1 {
    Formatting(cost: Finite(..), excluded_words: 0, reversed_lines:) -> {
      list.reverse(reversed_lines)
      |> list.map(fn(line) {
        list.map(line.words, fn(word) { word.content })
        |> string.join(with: " ")
      })
      |> string.join(with: "\n")
    }
    Formatting(cost: Finite(..), ..) | Formatting(cost: Infinite, ..) ->
      panic as "no formatting available"
  }
}

type Word {
  Word(content: String, width: Int)
}

fn format_loop(
  paragraph: List(Word),
  limit: Int,
  max_words: Int,
  excluded_words: Int,
  is_last_line: Bool,
  cache: Dict(Int, Formatting),
) -> #(Dict(Int, Formatting), Formatting) {
  use <- cached(cache, excluded_words)
  case paragraph {
    // An empty paragraph counts as already formatted and has no cost!
    [] -> #(cache, Formatting(Finite(0), 0, []))
    // Otherwise we need to think harder to find a good way to format it...
    [_, ..] -> {
      // A paragraph can have at most `max_words` words, there's no escaping it.
      // The idea is the following:
      //   - we know a line can have at most `max_words` words, there's no
      //     escaping it.
      //   - so we check all the possible ways of building a line out of this
      //     paragraph: a line with 1 word, a line with 2 words, ..., a line
      //     with `max_words` words
      //   - for each of those lines, we try and format the rest of the
      //     paragraph the best we can
      //   - finally we see which line results in the best formatting _overall_
      //
      // The `int.range` loop you see here does exactly that: it goes over the
      // numbers `1, 2, ..., max_words` and keeps track of the best formatting
      // it finds, returning it in the end!
      let acc = #(cache, Formatting(Infinite, -1, []))
      use #(cache, current_best), words_in_line <- int.range(max_words, 0, acc)
      // We take a line with the given number of words...
      let #(words, rest) = split_reverse(paragraph, words_in_line)
      // ...and try and format the remaining paragraph the best we can
      let #(cache, formatting) =
        { excluded_words + words_in_line }
        |> format_loop(rest, limit, max_words, _, False, cache)
      // ...finally we pick the best formatting between the one we found and the
      // best one we've seen so far.
      let formatting =
        formatting
        |> add_line(new_line(words:, limit:, is_last_line:), excluded_words)
        |> less_costly_formatting(current_best)
      #(cache, formatting)
    }
  }
}

fn split_reverse(list: List(a), at index: Int) -> #(List(a), List(a)) {
  split_reverse_loop(list, index, [])
}

fn split_reverse_loop(
  list: List(a),
  n: Int,
  taken: List(a),
) -> #(List(a), List(a)) {
  case n <= 0 {
    True -> #(taken, list)
    False ->
      case list {
        [] -> #(taken, [])
        [first, ..rest] -> split_reverse_loop(rest, n - 1, [first, ..taken])
      }
  }
}

fn cached(
  cache: Dict(Int, Formatting),
  excluded_words: Int,
  continue: fn() -> #(Dict(Int, Formatting), Formatting),
) -> #(Dict(Int, Formatting), Formatting) {
  case dict.get(cache, excluded_words) {
    Ok(result) -> #(cache, result)
    Error(_) -> {
      let #(cache, formatting) = continue()
      let cache = dict.insert(cache, formatting.excluded_words, formatting)
      #(cache, formatting)
    }
  }
}

/// Adds two costs together.
///
fn cost_add(one: Cost, other: Cost) -> Cost {
  case one, other {
    Finite(cost: one), Finite(cost: other) -> Finite(cost: one + other)
    Infinite, _ | _, Infinite -> Infinite
  }
}

/// Adds a line to the given formatting, also updating the number of excluded
/// words so far.
///
fn add_line(
  formatting: Formatting,
  line: Line,
  excluded_words: Int,
) -> Formatting {
  let reversed_lines = [line, ..formatting.reversed_lines]
  let cost = cost_add(formatting.cost, line.cost)
  Formatting(cost:, excluded_words:, reversed_lines:)
}

/// Picks the less costly formatting of the two.
///
fn less_costly_formatting(
  between one: Formatting,
  and other: Formatting,
) -> Formatting {
  case one.cost, other.cost {
    _, Infinite -> one
    Infinite, _ -> other
    Finite(cost: cost_one), Finite(cost: cost_other) ->
      case cost_one < cost_other {
        True -> one
        False -> other
      }
  }
}

/// Creates a new line from the words that compose it.
/// This also needs to know the maximum allowed width of a line and if it is the
/// last one to properly compute its cost.
///
fn new_line(
  words words: List(Word),
  limit limit: Int,
  is_last_line is_last_line: Bool,
) -> Line {
  let width = line_width(words)
  let cost = case limit - width {
    // Any line going over the limit is penalised so that it's never chosen.
    leftover_spaces if leftover_spaces < 0 -> Infinite

    // It's aesthetically pleasing to keep the final line shorter than
    // the other ones, so we only penalise it if it goes over half of the limit,
    // otherwise it never influences the total cost.
    _ if is_last_line ->
      case width - limit / 2 {
        over_middle if over_middle > 0 -> Finite(over_middle * over_middle)
        _ -> Finite(0)
      }

    // A line is penalised for any empty leftover space at the end of the line,
    // the more empty spaces, the more it is discouraged!
    leftover_spaces ->
      Finite(leftover_spaces * leftover_spaces * leftover_spaces)
  }

  Line(words:, width:, cost:)
}

/// Computes how many columns the given list of words will occupy, if there is
/// a space in between each word.
fn line_width(words: List(Word)) -> Int {
  case words {
    [word, ..rest] -> line_width_loop(rest, word.width)
    [] -> 0
  }
}

fn line_width_loop(line: List(Word), spaces: Int) -> Int {
  case line {
    [] -> spaces
    [word, ..rest] -> line_width_loop(rest, spaces + 1 + word.width)
  }
}

pub fn example_text() {
  "Having had some time at my disposal when in London, I had visited the
British Museum, and made search among the books and maps in the library
regarding Transylvania; it had struck me that some foreknowledge of the
country could hardly fail to have some importance in dealing with a
nobleman of that country. I find that the district he named is in the
extreme east of the country, just on the borders of three states,
Transylvania, Moldavia and Bukovina, in the midst of the Carpathian
mountains; one of the wildest and least known portions of Europe. I was
not able to light on any map or work giving the exact locality of the
Castle Dracula, as there are no maps of this country as yet to compare
with our own Ordnance Survey maps; but I found that Bistritz, the post
town named by Count Dracula, is a fairly well-known place. I shall enter
here some of my notes, as they may refresh my memory when I talk over my
travels with Mina"
}

pub fn greedy(paragraph: String, max_width: Int) -> String {
  let words = string.split(paragraph, on: " ")
  case words {
    [] -> ""
    [first, ..words] ->
      greedy_loop(words, string_width.line(first), max_width, first)
  }
}

fn greedy_loop(
  words: List(String),
  current_width: Int,
  max_width: Int,
  acc: String,
) -> String {
  case words {
    [] -> acc
    [first, ..rest] -> {
      let width = string_width.line(first)
      case width + current_width + 1 {
        new_width if new_width > max_width ->
          greedy_loop(rest, width, max_width, acc <> "\n" <> first)
        new_width ->
          greedy_loop(rest, new_width, max_width, acc <> " " <> first)
      }
    }
  }
}
