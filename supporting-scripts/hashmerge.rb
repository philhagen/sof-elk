# SOF-ELK® Supporting script
# (C)2026 Lewes Technology Consulting, LLC
#
# This script merges one or more hashes into a target hash. Shared fields
# become deduplicated, sorted arrays. Single-item fields remain single fields.
#
# The source fields are removed from the event unless remove_source is set to false

# for example, with source => "fieldlist" and target => "merge_to"
# - source: { "fieldlist": "merge_from", "merge_from": { "a": "foo", "b": 123, "c": "blah" }, "merge_to": { "a": "bar", "b": 456, "d": "xyz" } }
# - result: { "fieldlist": "merge_from", "merge_to": { "a": [ "bar", "foo" ], "b": [ 123, 456], "c": "blah", "d": "xyz" } }

# the value of `params` is the value of the hash passed to `script_params`
# in the logstash configuration
def register(params)
  @source_names_field = params.fetch("source")
  @target_field = params.fetch("target")
  @remove_source = params.fetch("remove_source", true).to_s.downcase != "false"
end

# the filter method receives an event and must return a list of events.
# Dropping an event means not including it in the return array,
# while creating new ones only requires you to add a new instance of
# LogStash::Event to the returned array
def filter(event)
  source_name_fields = as_array(event.get(@source_names_field)).compact

  if source_name_fields.empty?
    return [event]
  end

  target_contents = event.get(@target_field) || {}
  if ! target_contents.is_a?(Hash)
    event.tag("merge_target_not_hash")
    return [event]
  end

  merged_fields = []
  for source_field in source_name_fields
    if source_field == @target_field
      next
    end

    source_contents = event.get(source_field)

    if ! source_contents.is_a?(Hash) || source_contents.empty?()
      next
    end

    target_contents = merge_hashes(target_contents, source_contents)
    merged_fields << source_field
  end

  if ! merged_fields.empty?
    event.set(@target_field, target_contents)

    if @remove_source
      for field in merged_fields
        event.remove(field)
      end
    end      
  end

  return [event]
end

def merge_hashes(target, source_contents)
  target.merge(source_contents) do |_key, old_value, new_value|
    if old_value.is_a?(Hash) && new_value.is_a?(Hash)
      merge_hashes(old_value, new_value)
    else
      (as_array(new_value) + as_array(old_value)).compact.uniq.sort_by { |v| v.is_a?(Numeric) ? [0, v] : [1, v.to_s] }
    end
  end
end

def as_array(value)
  if value.is_a?(Array)
    return value
  else
    return [value]
  end
end

## Validation tests
test "merge hashes with same structures" do
  parameters {{ "source" => "fieldlist", "target" => "to" }}
  in_event {{ "fieldlist" => "from", "from" => { "a" => "abc", "b" => 123 }, "to" => { "a" => "def", "b" => 456 } }}
  expect("the resulting hash with values merged to arrays") { |events|
    events.first.get("from").nil? &&
    events.first.get("to") == { "a" => [ "abc", "def" ], "b" => [ 123, 456 ] }
  }
end

test "merge hashes with same structures but retain source" do
  parameters {{ "source" => "fieldlist", "target" => "to", "remove_source" => false }}
  in_event {{ "fieldlist" => "from", "from" => { "a" => "abc", "b" => 123 }, "to" => { "a" => "def", "b" => 456 } }}
  expect("the resulting hash with values in arrays, source is intact") { |events|
    events.first.get("from") == { "a" => "abc", "b" => 123 } &&
    events.first.get("to") == { "a" => [ "abc", "def" ], "b" => [ 123, 456 ] }
  }
end

test "merge to nonexistent target" do
  parameters {{ "source" => "fieldlist", "target" => "to" }}
  in_event {{ "fieldlist" => "from", "from" => { "a" => "abc", "b" => 123 } }}
  expect("the resulting hash with values matching the source") { |events|
    events.first.get("from").nil? &&
    events.first.get("to") == { "a" => "abc", "b" => 123 }
  }
end

test "merge nested hash objects with solo fields to nonexistent target" do
  parameters {{ "source" => "fieldlist", "target" => "to" }}
  in_event {{ "fieldlist" => "from", "from" => { "a" => "abc", "b" => { "y" => 123, "z" => "foo" } } }}
  expect("the resulting nested hash is the same as the source") { |events|
    events.first.get("from").nil? &&
    events.first.get("to") == { "a" => "abc", "b" => { "y" => 123, "z" => "foo" } }
  }
end

test "merge nested hash objects with existing arrays to nonexistent target" do
  parameters {{ "source" => "fieldlist", "target" => "to" }}
  in_event {{ "fieldlist" => "from", "from" => { "a" => [ "abc", "def" ], "b" => { "y" => 123, "z" => "foo" } } }}
  expect("the resulting nested hash is the same as the source") { |events|
    events.first.get("from").nil? &&
    events.first.get("to") == { "a" => [ "abc", "def" ], "b" => { "y" => 123, "z" => "foo" } }
  }
end

test "merge shared nested keys and existing arrays" do
  parameters {{ "source" => "fieldlist", "target" => "to" }}
  in_event {{ "fieldlist" => "from", "from" => { "a" => { "y" => [ 123, 456 ], "b" => "foo" } }, "to" => { "a" => { "y" => 789, "b" => "bar" } } }}
  expect("the resulting nested hash merged common fields and unchanged unique fields") { |events|
    events.first.get("from").nil? &&
    events.first.get("to") == { "a" => { "y" => [123, 456, 789 ], "b" => [ "bar", "foo" ] } }
  }
end

test "merge multiple sources skip non-hash sources" do
  parameters {{ "source" => "fieldlist", "target" => "to" }}
  in_event {{ "fieldlist" => [ "from1_hash", "from2_hash", "from3_string", "from4_missing" ], "from1_hash" => { "a" => 1 }, "from2_hash" => { "a" => 2 }, "from3_string" => "x", "to" => { "a" => 3 } }}
  expect("the sources are merged to the target and removed") { |events|
    events.first.get("from1_hash").nil? &&
    events.first.get("from2_hash").nil? &&
    events.first.get("from3_string") == "x" &&
    events.first.get("from4_missing").nil? &&
    events.first.get("to") == { "a" => [ 1, 2, 3 ] }
  }
end
