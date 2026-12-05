///|
let view_source : String = "<div id=\"a\" class=\"x y\" data-q=\"1&amp;2\"><p>one</p><!--c--><p>two</p></div>"

///|
test "attributes view reads without copying" {
  let doc = @html.parse(view_source)
  let div = doc.find("div").unwrap()
  let attrs = div.attributes()
  assert_eq(attrs.length(), 3)
  assert_false(attrs.is_empty())
  assert_eq(attrs.get("id"), Some("a"))
  assert_eq(attrs.get("CLASS"), Some("x y"))
  assert_eq(attrs.get("data-q"), Some("1&2"))
  assert_eq(attrs.get("missing"), None)
  assert_true(attrs.has("class"))
  assert_false(attrs.has("style"))
  let seen : Array[String] = []
  attrs.each(fn(name, value) { seen.push("\{name}=\{value}") })
  assert_eq(seen, ["id=a", "class=x y", "data-q=1&2"])
}

///|
test "attributes view compares by content" {
  let doc = @html.parse(
    "<i a=\"1\" b=\"2\"></i><i a=\"1\" b=\"2\"></i><i a=\"1\"></i>",
  )
  let items = doc.all("i")
  assert_eq(items[0].attributes(), items[1].attributes())
  assert_true(items[0].attributes() != items[2].attributes())
  assert_eq(items[0].attributes().to_map(), { "a": "1", "b": "2" })
}

///|
test "attributes view on an element without attributes" {
  let doc = @html.parse("<p>x</p>")
  let attrs = doc.find("p").unwrap().attributes()
  assert_eq(attrs.length(), 0)
  assert_true(attrs.is_empty())
  assert_eq(attrs.get("id"), None)
}

///|
test "cursor navigates children and siblings" {
  let doc = @html.parse(view_source)
  let root = doc.cursor()
  assert_eq(root.kind(), @html.NodeKind::Document)
  assert_true(root.parent() is None)
  assert_true(root.next_sibling() is None)
  assert_true(root.node() is None)
  let div = root.first_child().unwrap()
  assert_eq(div.kind(), @html.NodeKind::Element)
  assert_eq(div.element().unwrap().name(), "div")
  assert_true(div.parent().unwrap().kind() == @html.NodeKind::Document)
  let first = div.first_child().unwrap()
  assert_eq(first.kind(), @html.NodeKind::Element)
  assert_eq(first.element().unwrap().name(), "p")
  let text = first.first_child().unwrap()
  assert_eq(text.kind(), @html.NodeKind::Text)
  assert_true(text.element() is None)
  assert_true(text.first_child() is None)
  let comment = first.next_sibling().unwrap()
  assert_eq(comment.kind(), @html.NodeKind::Comment)
  assert_eq(comment.next_sibling().unwrap().kind(), @html.NodeKind::Element)
  assert_true(comment.next_sibling().unwrap().next_sibling() is None)
}

///|
test "walk visits every descendant in document order" {
  let doc = @html.parse(view_source)
  let walked : Array[Int32] = []
  doc.walk(fn(cursor) { walked.push(cursor.node().unwrap().start()) })
  let expected : Array[Int32] = []
  fn collect(node : @html.Node, out : Array[Int32]) -> Unit {
    match node {
      @html.Node::Element(element) => {
        out.push(element.start())
        for child in element.children() {
          collect(child, out)
        }
      }
      _ => out.push(node.start())
    }
  }
  for child in doc.children() {
    collect(child, expected)
  }
  assert_eq(walked, expected)
}

///|
test "walk on an element excludes the element itself" {
  let doc = @html.parse("<ul><li>a</li><li>b</li></ul>")
  let list = doc.find("ul").unwrap()
  let mut elements = 0
  let mut texts = 0
  list.walk(fn(cursor) {
    match cursor.kind() {
      @html.NodeKind::Element => elements += 1
      @html.NodeKind::Text => texts += 1
      _ => ()
    }
  })
  assert_eq(elements, 2)
  assert_eq(texts, 2)
}

///|
test "cursor starts at an element" {
  let doc = @html.parse("<ul><li>a</li></ul>")
  let list = doc.find("ul").unwrap()
  let at = list.cursor()
  assert_eq(at.kind(), @html.NodeKind::Element)
  assert_eq(at.element().unwrap(), list)
  assert_eq(at.first_child().unwrap().kind(), @html.NodeKind::Element)
}

///|
test "cursor reports a directive node" {
  let doc = @html.parse("<!doctype html><p>x</p>")
  let first = doc.cursor().first_child().unwrap()
  assert_eq(first.kind(), @html.NodeKind::Directive)
  assert_true(first.element() is None)
}

///|
test "attributes debug representation reports the count" {
  let doc = @html.parse(view_source)
  let attrs = doc.find("div").unwrap().attributes()
  debug_inspect(
    attrs,
    content=(
      #|"Attributes(3)"
    ),
  )
}
