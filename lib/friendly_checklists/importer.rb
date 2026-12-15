# frozen_string_literal: true

module FriendlyChecklists
  class Importer
    class Blocked < StandardError
      attr_reader :result

      def initialize(message = nil, result = nil)
        super(message)
        @result = result
      end
    end

    class VerificationFailed < Blocked; end

    Result = Struct.new(:blocking, :warnings, :stats)
    Source = Struct.new(:rows, :by_issue, :issues, :principals, :items)

    ROLE_MAP = LegacyPermissions::MAP

    REQUIRED_COLUMNS = %w[id issue_id subject is_done is_section position created_at updated_at].freeze
    OPTIONAL_COLUMNS = %w[assigned_to_id due_date].freeze

    def initialize(source_table: 'checklists', templates_table: 'checklist_templates')
      @source = source_table
      @templates = templates_table
    end

    def audit
      result = Result.new([], [], {})
      data = load_data(result)
      analyze(data, result) if data
      result
    end

    def apply!(force: false)
      if FriendlyChecklists.enabled? && !force
        raise Blocked, 'plugin is already enabled (live): re-import blocked, use FORCE=1 to override'
      end

      result = Result.new([], [], {})
      ActiveRecord::Base.transaction do
        data = load_data(result)
        analyze(data, result) if data
        raise Blocked.new(result.blocking.join("\n"), result) if result.blocking.any?

        keep_ids = !FriendlyChecklistItem.exists?
        result.stats[:inserted] = insert_rows(data, keep_ids: keep_ids)
        reset_pk_sequence if keep_ids && result.stats[:inserted].positive?
        result.stats[:ids_preserved] = keep_ids
        data.by_issue.each_key { |issue_id| renumber_issue(issue_id, data) }
        result.stats[:roles_changed] = map_roles
        verify!(data, result)
      end
      result
    end

    private

    def load_data(result)
      conn = ActiveRecord::Base.connection
      unless conn.table_exists?(@source)
        result.blocking << "source table #{@source} does not exist"
        return nil
      end
      cols = conn.columns(@source).map(&:name)
      missing = REQUIRED_COLUMNS - cols
      if missing.any?
        result.blocking << "source table #{@source} is missing required columns: #{missing.join(', ')}"
        return nil
      end

      templates = conn.table_exists?(@templates) ? conn.select_value("SELECT COUNT(*) FROM #{@templates}").to_i : 0
      result.stats[:templates] = templates
      result.blocking << "#{@templates} is not empty: import templates first (spec 11)" if templates.positive?

      rows = read_rows(conn, cols)
      result.stats[:source_rows] = rows.size
      result.stats[:legacy_roles] = legacy_role_counts
      issue_ids = rows.filter_map { |r| r[:issue_id] }.uniq
      issues = Issue.where(id: issue_ids).index_by(&:id)
      principals = Principal.where(id: rows.filter_map { |r| r[:assigned_to_id] }.uniq).pluck(:id).to_set
      items = FriendlyChecklistItem.where(legacy_id: rows.map { |r| r[:id] }).index_by(&:legacy_id)
      by_issue = rows.select { |r| r[:issue_id] && issues.key?(r[:issue_id]) }.group_by { |r| r[:issue_id] }
      result.stats[:issues] = by_issue.size
      Source.new(rows, by_issue, issues, principals, items)
    end

    def read_rows(conn, cols)
      select = (REQUIRED_COLUMNS + (OPTIONAL_COLUMNS & cols)).join(', ')
      conn.select_all("SELECT #{select} FROM #{@source} ORDER BY issue_id, position, id").to_a.map do |h|
        due, bad = cast_date(h['due_date'])
        {
          id: h['id'].to_i, issue_id: h['issue_id'].presence&.to_i, subject: h['subject'].to_s.strip,
          is_done: bool(h['is_done']), is_section: bool(h['is_section']), position: h['position'],
          bad_bool: !(bool_domain?(h['is_done']) && bool_domain?(h['is_section'])),
          assigned_to_id: h['assigned_to_id'].presence&.to_i, due_date: due, bad_due: bad, raw_due: h['due_date'],
          created_at: h['created_at'], updated_at: h['updated_at']
        }
      end
    end

    def legacy_role_counts
      counts = ROLE_MAP.keys.index_with { 0 }
      Role.find_each do |role|
        ROLE_MAP.each_key { |p| counts[p] += 1 if role.permissions.include?(p) }
      end
      counts
    end

    def analyze(data, result)
      assignable = Hash.new do |h, issue_id|
        h[issue_id] = data.issues[issue_id].assignable_users.map(&:id).to_set
      end
      data.rows.each do |r|
        result.blocking << "row #{r[:id]}: issue_id is NULL" if r[:issue_id].nil?
        result.blocking << "row #{r[:id]}: invalid boolean in is_done/is_section" if r[:bad_bool]
        result.warnings << "row #{r[:id]}: position is NULL, ordered by id" if r[:position].nil?
        if r[:subject].blank? || r[:subject].length > 512
          result.blocking << "row #{r[:id]}: subject blank or longer than 512"
        end
        result.blocking << "row #{r[:id]}: invalid due_date #{r[:raw_due].inspect}" if r[:bad_due]
        if r[:issue_id] && !data.issues.key?(r[:issue_id])
          result.warnings << "row #{r[:id]}: issue #{r[:issue_id]} does not exist, skipped"
        end
        if r[:assigned_to_id] && !data.principals.include?(r[:assigned_to_id])
          result.warnings << "row #{r[:id]}: assignee #{r[:assigned_to_id]} does not exist, cleared"
        elsif r[:assigned_to_id] && data.issues.key?(r[:issue_id]) &&
              !assignable[r[:issue_id]].include?(r[:assigned_to_id])
          result.warnings << "row #{r[:id]}: assignee #{r[:assigned_to_id]} is no longer assignable, kept"
        end
        if r[:is_section] && (r[:is_done] || r[:assigned_to_id] || r[:due_date])
          result.warnings << "row #{r[:id]}: section with done/assignee/due normalized"
        end
        item = data.items[r[:id]]
        if item && digest_item(item) != digest(r, data)
          result.blocking << "row #{r[:id]}: conflict with existing item #{item.id}"
        end
      end

      counts = FriendlyChecklistItem.where(issue_id: data.by_issue.keys).group(:issue_id).count
      data.by_issue.each do |issue_id, list|
        total = counts.fetch(issue_id, 0) + list.count { |r| !data.items.key?(r[:id]) }
        if total > MAX_PER_ISSUE
          result.warnings << "issue #{issue_id}: #{total} items exceed the limit of #{MAX_PER_ISSUE}"
        end
      end

      legacy_details.find_each do |d|
        next unless Snapshot.legacy_changes(d.old_value, d.value).nil?

        result.warnings << "journal #{d.journal_id}: unparseable legacy checklist JSON"
      end
    end

    def normalize(r, data)
      section = r[:is_section]
      assignee = r[:assigned_to_id] && data.principals.include?(r[:assigned_to_id]) ? r[:assigned_to_id] : nil
      {
        subject: r[:subject], is_section: section, is_done: section ? false : r[:is_done],
        assigned_to_id: section ? nil : assignee, due_date: section ? nil : r[:due_date]
      }
    end

    def digest(r, data)
      n = normalize(r, data)
      [r[:issue_id], n[:subject], n[:is_section], n[:is_done], n[:assigned_to_id], n[:due_date]]
    end

    def digest_item(item)
      [item.issue_id, item.subject, item.is_section, item.is_done, item.assigned_to_id, item.due_date]
    end

    def sorted_source(list)
      list.sort_by { |r| [r[:position].nil? ? 1 : 0, r[:position].to_i, r[:id]] }
    end

    # Into an empty table the legacy ids are kept as item ids (so API clients
    # holding legacy ids keep working); otherwise new ids come from the sequence.
    def insert_rows(data, keep_ids: false)
      done_info = legacy_done_info
      inserts = []
      data.by_issue.each do |issue_id, list|
        sorted_source(list).each_with_index do |r, index|
          next if data.items.key?(r[:id])

          n = normalize(r, data)
          info = n[:is_done] ? done_info[r[:id].to_s] : nil
          attrs = n.merge(issue_id: issue_id, legacy_id: r[:id], position: index + 1,
                          done_by_id: info&.first, done_at: info&.last,
                          created_at: r[:created_at] || Time.current, updated_at: r[:updated_at] || Time.current)
          attrs[:id] = r[:id] if keep_ids
          inserts << attrs
        end
      end
      FriendlyChecklistItem.insert_all!(inserts) if inserts.any?
      inserts.size
    end

    def reset_pk_sequence
      conn = ActiveRecord::Base.connection
      conn.reset_pk_sequence!(FriendlyChecklistItem.table_name) if conn.respond_to?(:reset_pk_sequence!)
    end

    def renumber_issue(issue_id, data)
      legacy_order = sorted_source(data.by_issue[issue_id]).each_with_index.to_h { |r, i| [r[:id], i] }
      items = FriendlyChecklistItem.where(issue_id: issue_id).to_a
      legacy, native = items.partition { |i| i.legacy_id && legacy_order.key?(i.legacy_id) }
      ordered = legacy.sort_by { |i| legacy_order[i.legacy_id] } + native.sort_by { |i| [i.position, i.id] }
      ordered.each_with_index do |item, index|
        item.update_column(:position, index + 1) if item.position != index + 1
      end
    end

    def verify!(data, result)
      fail_with = lambda do |msg|
        result.blocking << msg
        raise VerificationFailed.new("VERIFICATION FAILED: #{msg}", result)
      end
      data.by_issue.each do |issue_id, list|
        dest = FriendlyChecklistItem.where(issue_id: issue_id).order(:position, :id).to_a
        unless dest.map(&:position) == (1..dest.size).to_a
          fail_with.call("issue #{issue_id}: positions are not 1..#{dest.size}")
        end
        dest.each do |i|
          if i.is_section && (i.is_done || i.assigned_to_id || i.due_date)
            fail_with.call("item #{i.id}: section with done/assignee/due")
          end
          if !i.is_done && (i.done_by_id || i.done_at)
            fail_with.call("item #{i.id}: not done but has done_by/done_at")
          end
        end

        order = sorted_source(list).map { |r| r[:id] }
        by_legacy = dest.select(&:legacy_id).index_by(&:legacy_id)
        expected = order.each_with_index.map { |id, _| id }
        actual_ids = dest.map(&:legacy_id).compact & order
        unless actual_ids.size == expected.size
          fail_with.call("issue #{issue_id}: expected #{expected.size} imported items, found #{actual_ids.size}")
        end
        unless actual_ids == expected
          fail_with.call("issue #{issue_id}: imported item order differs from source")
        end
        list.each do |r|
          item = by_legacy[r[:id]]
          fail_with.call("row #{r[:id]}: field mismatch after import") unless digest_item(item) == digest(r, data)
        end
      end
    end

    def legacy_details
      JournalDetail.where(property: LEGACY_PROPERTY, prop_key: LEGACY_KEY)
    end

    def legacy_done_info
      info = {}
      legacy_details.joins(:journal).order('journals.created_on ASC, journals.id ASC, journal_details.id ASC')
                    .includes(:journal).each do |d|
        (Snapshot.legacy_changes(d.old_value, d.value) || []).each do |change|
          info[change.key] = [d.journal.user_id, d.journal.created_on] if change.kind == :done
          info.delete(change.key) if change.kind == :undone
        end
      end
      info
    end

    def map_roles
      changed = 0
      Role.find_each do |role|
        add = ROLE_MAP.select { |legacy, ours| role.permissions.include?(legacy) && !role.permissions.include?(ours) }.values
        next if add.empty?

        role.add_permission!(*add)
        changed += 1
      end
      changed
    end

    def bool(value)
      FriendlyChecklists.truthy?(value)
    end

    def bool_domain?(value)
      [true, false, 1, 0, '1', '0', 't', 'f', 'true', 'false'].include?(value)
    end

    def cast_date(value)
      return [nil, false] if value.blank?
      return [value.to_date, false] if value.respond_to?(:to_date) && !value.is_a?(String)

      [Date.iso8601(value.to_s), false]
    rescue ArgumentError
      [nil, true]
    end
  end
end
