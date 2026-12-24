# SOF-ELK® Supporting script
# (C)2026 Lewes Technology Consulting, LLC
#
# This script deduplicates elements in all fields provided in a named array field
# Each field named in the array is overwritten with the deduplicated version
# for example, with source_fields => "[meta][fields]":
# - source: { "meta": { "fields": ["foo"] }, "foo": [ "aaa", "bbb", "aaa" ], "bar": { "ack": [ 1, 2, 1 ] } }
# - result: { "meta": { "fields": ["foo"] }, "foo": [ "aaa", "bbb" ], "bar": { "ack": [ 1, 2 ] } }

# the value of `params` is the value of the hash passed to `script_params`
# in the logstash configuration
def register(params)
  @names_field = params.fetch("source_fields")
end

# the filter method receives an event and must return a list of events.
# Dropping an event means not including it in the return array,
# while creating new ones only requires you to add a new instance of
# LogStash::Event to the returned array
def filter(event)
  source_fields = Array(event.get(@names_field))
  if source_fields == []
    return [event]
  end

  for source in source_fields do
    source_data = event.get(source)

    if source_data.nil?
        next
    end

    unless source_data.is_a?(Array)
#      event.tag("_deduplicate_#{source}_unexpected_type")
      next
    end

    deduplicated_data = source_data.uniq
    event.set(source, deduplicated_data)
  end

  return [event]
end

## Validation tests
test "single source field, single entry in array" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "x" ] }, "x" => [ "aaa" ] }}
  expect("the resulting element is a single-item array, the same as the input") { |events|
    events.first.get("[x]") == [ "aaa" ]
  }
end

test "multiple source fields, single source in each array" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "x", "y" ] }, "x" => [ "bbb", "bbb" ], "y" => [ "ccc", "ccc" ] }}
  expect("each source field is deduplicated in place") { |events|
    events.first.get("[x]") == [ "bbb" ] &&
    events.first.get("[y]") == [ "ccc" ]
  }
end

test "single source field, two identical entries in source array" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "x" ] }, "x" => [ "aaa", "aaa" ] }}
  expect("the resulting element is just one entry") { |events|
    events.first.get("[x]") == [ "aaa" ]
  }
end

test "multiple source fields, multiple, unique entries in source array" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "x", "y" ] }, "x" => [ "aaa", "bbb", "ccc" ], "y" => [ "fff", "ggg", "hhh" ] }}
  expect("each resulting element is an array, the same as the input") { |events|
    events.first.get("[x]") == [ "aaa", "bbb", "ccc" ] &&
    events.first.get("[y]") == [ "fff", "ggg", "hhh" ]
  }
end

test "single source field, multiple, repeated entries in source array" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => ["x"] }, "x" => [ "aaa", "bbb", "ccc", "aaa", "ddd" ] }}
  expect("the resulting element is a deduplicated array"){ |events|
    events.first.get("[x]") == [ "aaa", "bbb", "ccc", "ddd" ]
  }
end

test "single, nested source field" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "[a][src]" ] }, "a" => { "src" => [ "x", "y", "x" ] } }}
  expect("the nested field is deduplicated") { |events|
    events.first.get("[a][src]") == [ "x", "y" ]
  }
end

test "multiple, nested source fields" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "[a][src]", "[b][foo]" ] }, "a" => { "src" => [ "x", "y", "x" ] }, "b" => { "foo" => [ "a", "x", "a" ] } }}
  expect("each nested field is deduplicated") { |events|
    events.first.get("[a][src]") == [ "x", "y" ] &&
    events.first.get("[b][foo]") == [ "a", "x" ]
  }
end

test "mix of nested and single fields" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "[a][src]", "x" ] }, "a" => { "src" => [ 1, 2, 1, 3 ] }, "x" => [ 8, 8, 8, 8, 8 ] }}
  expect("each of the nested and single fields is deduplicated") { |events|
    events.first.get("[a][src]") == [ 1, 2, 3 ] &&
    events.first.get("x") == [ 8 ]
  }
end

test "nonexistent source field" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "source" ] }, "source2" => [ "aaa", "bbb" ] }}
  expect("the event is unchanged") { |events|
    events.first.get("tags").nil? &&
    events.first.get("source2") == [ "aaa", "bbb" ]
  }
end

test "source field not an array" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "source" ] }, "source" => "aaa" }}
  expect("the event is tagged and the source field is unchanged") { |events|
    events.first.get("tags")&.include?("deduplicate:unexpected_type") &&
    events.first.get("source") == "aaa"
  }
end

test "single bad field" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "meta" => { "fields" => [ "x", "y" ] }, "x" => "zzz", "y" => [ "aaa", "aaa" ] }}
  expect("the event is tagged, y is deduplicated, and x is unchanged") { |events|
    events.first.get("[y]") == [ "aaa" ] &&
    events.first.get("[x]") == "zzz" &&
    events.first.get("tags")&.include?("deduplicate:unexpected_type")
  }
end

test "pointer field absent" do
  parameters {{ "source_fields" => "[meta][fields]" }}
  in_event {{ "x" => [ "aaa", "aaa" ] }}
  expect("the event is unchanged") { |events|
    events.first.get("x") == [ "aaa", "aaa" ] &&
    events.first.get("tags").nil?
  }
end
