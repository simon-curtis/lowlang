# The Low language

This is the syntax of Low in one program, then the rules that differ from Go and Rust. The program runs, and `low lint` passes it.

## One program

The program has two modules. A module is a directory, and the files in it share one namespace.

`colour/colour.low`:

```low
import std/text

pub enum ParseError {
    Empty
    BadDigit(at: i64)
}

/// Parses hexadecimal digits such as `ff8000` into one number.
pub fn parse(source: str) -> i64 ! ParseError {
    if source.len == 0 { fail Empty }
    var value = 0
    for at in 0..source.len {
        let digit = text.hex_digit(source[at])
        if digit < 0 { fail BadDigit(at) }
        value = value * 16 + digit
    }
    value
}
```

`colour/colour_test.low`, which `low test colour` runs:

```low
import std/testing

fn test_parse(t: *testing.T) {
    t.equal(parse("ff") or -1, 255)
    t.equal(parse("zz") or -1, -1)
}
```

`main.low`, which `low run main.low` runs:

```low
import colour
import std/maps
import std/math
import std/slices
import std/text

struct Point {
    x: i64
    y: i64 = 0
}

enum Shape {
    Circle(radius: f64)
    Rect(width: f64, height: f64)
    Empty
}

const limit = 10

fn area(shape: Shape) -> f64 {
    match shape {
        Circle(radius) => math.pi * radius * radius
        Rect(width, height) => width * height
        Empty => 0.0
    }
}

fn grade(score: i64, pass: i64) -> str {
    match score {
        0 => "zero"
        limit => "limit"
        (pass) => "pass"
        < 0 => "negative"
        _ => "other"
    }
}

fn shift(mut point: Point, by: i64) {
    point.x += by
}

fn first_even(numbers: i64[]) -> i64? {
    for number in numbers {
        if number % 2 == 0 { return number }
    }
    none
}

fn largest[T: Ord](items: T[]) -> T? {
    slices.max(items)
}

fn main() ! colour.ParseError {
    let name = "low"
    var count = 0
    count += 1

    var point = Point { x: 1 }
    point.shift(2)
    let shared = new(Point { x: 5, y: 6 })
    shared.x += 1

    var numbers: i64[] = [3, 1, 4]
    numbers.push(1)
    numbers.sort()
    let doubled = numbers.map(fn(number) number * 2)
    let odd = numbers.filter(fn(number) { !(number % 2 == 0) })
    let total = doubled |> slices.sum()
    let last = numbers.pop() ?? -1

    let ages: [str: i64] = [:]
    ages["ada"] = 36
    ages["bob"] += 1
    let ada = ages["ada"] ?? 0
    let names = maps.sorted_keys(ages)

    let parts = "a,b,c".split(',')
    let shout = name.upper().pad_left(6, '*')

    let orange = colour.parse("ff8000")?
    let fallback = colour.parse("zz") or -1
    let handled = colour.parse("") catch {
        Empty => 0
        BadDigit(at) => at
    }

    let even = first_even(numbers) ?? 0
    let sign = "positive" when orange > 0 else "negative"
    let letter: u8 = 'a'
    let next = i64(letter) + 1

    print("{name} {count} {point.x} {shared.x} {total} {last} {ada} {names.len} {shout} {odd.len}")
    print("{orange:x6} {fallback} {handled} {even} {sign} {next} {area(Circle(1.0)):f2}")
    print("{grade(10, 7)} {grade(7, 7)} {largest(numbers) ?? 0} {name,-6}| {{braces}}")
    for index, part in parts { print("{index} {part}") }
    for person, age in ages { print("{person}={age}") }
}
```

A value that owns a resource has a `drop`. Bind it with `using`, and Low releases it when the block ends:

```low
import std/file
import std/io

fn main() ! io.Error {
    using note = file.open("note.txt")?
    let buffer: u8[] = [0, 0, 0]
    let count = note.read(buffer)?
    print(count)
}
```

## Rules that differ from Go and Rust

### Statements and bindings

- A newline ends a statement. A block is an expression, and its last expression is its value. Use `return` only to leave early.
- `let` can't be assigned again. `var` can.
- These are errors: a local that nothing reads, an import that nothing uses, and a second binding of a name in one scope. `let _ = value` drops a value on purpose.
- These are errors too, because the code can't mean what it says: an assignment that nothing reads, `x == x`, a condition that is always true or always false, a condition that an earlier branch tested, and an `if` whose branches are the same.
- A struct is a copy. Changing a field of a local copy that nothing reads afterwards is an error. Write the copy back, or use a `*T`.
- A map, a `*T` pointer and the elements of a slice change through a `let`. Use `var` when you assign the name again, or call `push`, `pop` or `truncate` on it.
- A module has no variables. A `const` holds a number, a `bool` or a `str`. For a table, write a function that returns it.
- Lint flags a name of one letter. Name each thing for what it holds.

### Types

- The numbers are `i64`, `i32`, `u64`, `u32`, `u16`, `u8`, `f64` and `f32`. The two operands of an operator have the same type.
- A conversion is a call: `i64(letter)`, `f64(count)`, `u8(value)`.
- `+`, `-` and `*` panic when the result leaves the type. `u8(value)` panics when the value doesn't fit. A shift count outside the width of the type panics.
- For hashes, checksums and random numbers, keep the low bits on purpose: `hash *% prime +% 1`, `hash *%= prime`, `-%value`, `u8%(hash)`. Don't use these to silence a panic. Fix the range, or use a wider type.
- For numbers from a file, a peer or a user, `math.checked_add`, `checked_sub`, `checked_mul` and `checked_i64` return `none` when the result does not fit: `math.checked_mul(seconds, 1000) ?? fail Malformed`.
- `f64(a / b)` on integers is an error, since the division drops the fraction first. Write `f64(a) / f64(b)`.
- `T[]` is a slice, `[K: V]` is a map, `T?` is an optional and `*T` is a pointer.
- `new(value)` makes a pointer. A pointer is never null. For a pointer that can be absent, write `*T?`.
- `s[i]` is one byte, a `u8`. `for c in s` gives each code point as a `u32`.
- `'a'` is a `u32`. It's a `u8` where the code expects one.
- `[]` and `[:]` need a type from the code around them: `let ages: [str: i64] = [:]`.

### Functions and calls

- `x.f(a)` calls `f(x, a)`. So a function is also a method of its first parameter.
- A method call also finds the public functions of the modules that the file imports. `"a,b".split(',')` needs `import std/text`.
- A module has one function namespace. Two functions can't share a name, whatever their parameters are.
- A local can't share the name of a function that it calls.
- A `mut` parameter refers to the caller's variable. Call the function on that argument: `point.shift(2)`. Mark any other `mut` argument at the call: `low.swap(mut high)`.
- `x |> f(a)` also calls `f(x, a)`.
- A parameter that nothing reads is an error. Remove it, or start its name with `_` when a caller needs the shape.
- A closure is `fn(x) x * 2`. Put the body in braces when it starts with `!`: `fn(x) { !done(x) }`.
- A generic function is `fn largest[T: Ord](items: T[])`. The common constraints are `Eq`, `Ord`, `Hash`, `Number`, `Integer` and `Float`.

### Errors and optionals

- A function that can fail returns `T ! E`. `E` is an enum.
- `fail Variant` returns an error. `?` passes an error to the caller, which must have the same error enum.
- `catch Variant` wraps the error in a variant of the caller's enum and returns it. `catch { arms }` matches the error.
- `or value` drops the error and gives `value`. The value can leave too: `or return`, `or break`.
- You can't ignore a result. Every call that can fail takes `?`, `catch` or `or`.
- `m[k]` is a `V?`. Unwrap it with `??`. `m[k] += 1` starts from zero when the key is missing.
- `value when condition` is an optional. `value when condition else other` picks one of two values.

### Match

- A `match` covers every variant, or it ends with `_`.
- A variant arm binds the fields by position: `Rect(width, height) =>`.
- A literal or a `const` name compares with the subject. To compare with a local, write it in parentheses: `(pass) =>`.
- An arm that starts with an operator tests the subject: `< 0 =>`.
- An assignment is a statement. An arm that assigns takes braces: `Empty => { count = 0 }`.
- Where the code expects the enum, write a variant by its bare name: `fail Empty`, `area(Circle(1.0))`.

### Strings

- `"{expression}"` puts a value of any type into a string. `{{` and `}}` are plain braces.
- `"{value,width:format}"` aligns and formats. `{name,-6}` pads on the right, `{orange:x6}` writes six hex digits and `{ratio:f2}` writes two decimals.
- Query text is a constant. A `str` from a variable goes in as a parameter, and interpolating one into the text of `std/sql` or `std/orm` is an error.
- `a + b` joins two strings. `==` and `<` compare the contents.

### Structs

- A literal names its fields: `Point { x: 1 }`. You can leave out a field that has a default. `x` alone means `x: x`.
- A struct is a value. Assigning it or passing it makes a copy.
- Put a struct literal in parentheses when it's in an `if`, `for` or `match` condition.
- You can't bind a value that has a `drop` with `let` or `var`. Bind it with `using`.

### Modules and tests

- `import std/text` gives the name `text`. `import t = ui/text` gives the name `t`.
- A declaration or a struct field is private to its module unless you mark it `pub`.
- A project root holds a `build.low` file. Imports of your own modules start at that root.
- A test file ends in `_test.low`. A test is `fn test_<name>(t: *testing.T)`.
- A test that never uses its `t` is an error.
- `low test <dir>` runs the tests of one module. `low test <dir>/...` runs every module below it.
