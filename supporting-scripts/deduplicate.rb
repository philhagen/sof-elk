# SOF-ELK® Supporting script
# (C)2026 Lewes Technology Consulting, LLC
#
# This script deduplicates elements in an array
# If the destination field is not specified, the source field will be overwritten
# If the destination field already exists, it will be overwritten
# for example:
# - source: {"foo": [ "aaa", "bbb", "ccc", "aaa", "ddd" ] }
# - result: {"foo": [ "aaa", "bbb", "ccc", "ddd" ] }

# the value of `params` is the value of the hash passed to `script_params`
# in the logstash configuration
def register(params)
  @source_field = params.fetch("source_field")
  @destination_field = params.fetch("destination_field") || @source_field
end

# the filter method receives an event and must return a list of events.
# Dropping an event means not including it in the return array,
# while creating new ones only requires you to add a new instance of
# LogStash::Event to the returned array
def filter(event)
  source_data = event.get(@source_field)

  # if source field is not present
  if source_data.nil?
    event.tag("#{@source_field}_not_found")
    return [event]
  end

  unless source_data.is_a?(Array)
    event.tag("#{@source_field}_unexpected_type")
    return [event]
  end

  deduplicated_data = source_data.uniq

  event.set(@destination_field, deduplicated_data)
  return [event]
end

## Validation tests
test "single entry in source array" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source" => [ "aaa" ] }}
  expect("the resulting element is a single-item array, the same as the input") { |events|
    events.first.get("[dest]") == [ "aaa" ]
  }
end

test "destination omitted, source is deduplicated in place" do
  parameters {{ "source_field" => "source" }}
  in_event {{ "source" => [ "aaa", "bbb", "aaa" ] }}
  expect("the source field is deduplicated in place") { |events|
    events.first.get("[source]") == [ "aaa", "bbb" ]
  }
end

test "two identical entries in source array" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source" => [ "aaa", "aaa" ] }}
  expect("the resulting element is just one entry") { |events|
    events.first.get("[dest]") == [ "aaa" ]
  }
end

test "multiple, unique entries in source array" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source" => [ "aaa", "bbb", "ccc" ] }}
  expect("the resulting element is an array, the same as the input") { |events|
    events.first.get("[dest]") == [ "aaa", "bbb", "ccc" ]
  }
end

test "multiple, repeated entries in source array" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source" => [ "aaa", "bbb", "ccc", "aaa", "ddd" ] }}
  expect("the resulting element is a deduplicated array"){ |events|
    events.first.get("[dest]") == [ "aaa", "bbb", "ccc", "ddd" ]
  }
end

test "source and destination are the same field" do
  parameters {{ "source_field" => "source", "destination_field" => "source" }}
  in_event {{ "source" => [ "aaa", "bbb", "aaa" ] }}
  expect("the field is deduplicated in place") { |events|
    events.first.get("[source]") == [ "aaa", "bbb" ]
  }
end

test "existing destination is overwritten" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source" => [ "aaa", "aaa" ], "dest" => "old" }}
  expect("the destination holds the deduplicated array") { |events|
    events.first.get("[dest]") == [ "aaa" ]
  }
end

test "nested source and destination fields" do
  parameters {{ "source_field" => "[a][src]", "destination_field" => "[a][dst]" }}
  in_event {{ "a" => { "src" => [ "x", "y", "x" ] } }}
  expect("the nested destination is deduplicated") { |events|
    events.first.get("[a][dst]") == [ "x", "y" ]
  }
end

test "nonexistent source field" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source2" => [ "aaa", "bbb" ] }}
  expect("the event is tagged"){ |events|
    events.first.get("tags")&.include?("source_not_found")
  }
end

test "source field not an array" do
  parameters {{ "source_field" => "source", "destination_field" => "dest" }}
  in_event {{ "source" => "aaa" }}
  expect("the event is tagged"){ |events|
    events.first.get("tags")&.include?("source_unexpected_type")
  }
end
