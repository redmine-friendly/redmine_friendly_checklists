# frozen_string_literal: true

module FriendlyChecklists
  module Snapshot
    Change = Struct.new(:kind, :key, :subject, :from, :to)

    module_function

    def of(item)
      {
        'subject' => item.subject.to_s,
        'section' => item.is_section ? true : false,
        'done' => item.is_done ? true : false,
        'assigned_to_id' => item.assigned_to_id,
        'due_date' => item.due_date&.iso8601
      }
    end

    def dump(hash)
      hash&.to_json
    end

    def load(string)
      return nil if string.blank?

      value = JSON.parse(string)
      value.is_a?(Hash) ? value : nil
    rescue JSON::ParserError
      nil
    end

    def changes(before, after, key: nil)
      return [] if before.nil? && after.nil?
      if before.nil?
        return [Change.new(after['section'] ? :section_added : :added, key, after['subject'])]
      end
      if after.nil?
        return [Change.new(before['section'] ? :section_deleted : :deleted, key, before['subject'])]
      end

      subject = after['subject']
      list = []
      if before['subject'] != after['subject']
        list << Change.new(:renamed, key, subject, before['subject'], after['subject'])
      end
      if bool(before['done']) != bool(after['done'])
        list << Change.new(bool(after['done']) ? :done : :undone, key, subject)
      end
      if int(before['assigned_to_id']) != int(after['assigned_to_id'])
        to = int(after['assigned_to_id'])
        list << Change.new(to ? :assigned : :unassigned, key, subject, int(before['assigned_to_id']), to)
      end
      if before['due_date'].presence != after['due_date'].presence
        to = after['due_date'].presence
        list << Change.new(to ? :due : :due_cleared, key, subject, before['due_date'].presence, to)
      end
      list
    end

    def legacy_changes(old_json, new_json)
      old_list = legacy_list(old_json)
      new_list = legacy_list(new_json)
      return nil if old_list.nil? || new_list.nil?

      keys = (new_list.keys + old_list.keys).uniq
      keys.flat_map { |k| changes(old_list[k], new_list[k], key: k) }
    end

    def legacy_list(json)
      return {} if json.blank?

      value = JSON.parse(json)
      return nil unless value.is_a?(Array)

      value.each_with_object({}) do |row, h|
        next unless row.is_a?(Hash) && row['id']

        h[row['id'].to_s] = {
          'subject' => row['subject'].to_s,
          'section' => bool(row['is_section']),
          'done' => bool(row['is_done']),
          'assigned_to_id' => int(row['assigned_to_id']),
          'due_date' => row['due_date'].presence
        }
      end
    rescue JSON::ParserError
      nil
    end

    def bool(value)
      FriendlyChecklists.truthy?(value)
    end

    def int(value)
      value.to_s =~ /\A\d+\z/ ? value.to_i : nil
    end
  end
end
