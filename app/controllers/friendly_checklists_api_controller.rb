# frozen_string_literal: true

# JSON REST API on the legacy checklist paths (/issues/:issue_id/checklists.json,
# /checklists/:id.json). Every write goes through the FriendlyChecklists module API.
class FriendlyChecklistsApiController < ApplicationController
  BOOL_VALUES = { true => true, false => false, 1 => true, 0 => false,
                  '1' => true, '0' => false, 'true' => true, 'false' => false }.freeze

  accept_api_auth :index, :create, :update, :destroy

  before_action :require_enabled
  before_action :require_login
  before_action :find_issue, only: %i[index create]
  before_action :find_item, only: %i[update destroy]

  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
  rescue_from FriendlyChecklists::NotAuthorized, with: :render_forbidden
  rescue_from FriendlyChecklists::Invalid, with: :render_invalid
  rescue_from FriendlyChecklists::LimitExceeded, with: :render_limit
  rescue_from ActiveRecord::RecordInvalid do |e|
    render_invalid(e, e.record.errors.full_messages)
  end

  def index
    items = @issue.friendly_checklist_items.reorder(:position, :id).to_a
    render json: { checklists: items.map { |item| item_json(item) } }
  end

  def create
    attrs = checklist_params
    subject = attrs['subject']
    raise FriendlyChecklists::Invalid.new('subject must be a string', key: :fcl_error_not_string, name: 'subject') unless subject.is_a?(String)

    done = attrs.key?('is_done') ? parse_bool(attrs['is_done'], 'is_done') : false
    section = attrs.key?('is_section') ? parse_bool(attrs['is_section'], 'is_section') : false
    position = parse_position(attrs['position'])
    user = User.current
    item = nil
    Issue.transaction do
      item = FriendlyChecklists.add_items!(issue: @issue, user: user,
                                           items: [{ subject: subject, is_section: section }]).first
      item = FriendlyChecklists.toggle!(item, user, done: true) if done
      move(item, position) if position
    end
    render json: { checklist: item_json(item.reload) }, status: :created
  end

  def update
    attrs = checklist_params
    user = User.current
    if attrs.key?('subject') && !attrs['subject'].is_a?(String)
      raise FriendlyChecklists::Invalid.new('subject must be a string', key: :fcl_error_not_string, name: 'subject')
    end

    done = attrs.key?('is_done') ? parse_bool(attrs['is_done'], 'is_done') : nil
    position = parse_position(attrs['position'])
    toggle = !done.nil? && !(@item.is_section && !done)
    if !attrs.key?('subject') && !toggle && position.nil?
      allowed = FriendlyChecklists::Policy.can_edit?(user, @issue) ||
                FriendlyChecklists::Policy.can_toggle?(user, @item)
      raise FriendlyChecklists::NotAuthorized unless allowed
    end

    Issue.transaction do
      FriendlyChecklists.update_item!(@item, user, 'subject' => attrs['subject']) if attrs.key?('subject')
      FriendlyChecklists.toggle!(@item, user, done: done) if toggle
      move(@item, position) if position
    end
    head :no_content
  end

  def destroy
    FriendlyChecklists.destroy_item!(@item, User.current)
    head :no_content
  end

  private

  def require_enabled
    render_not_found unless FriendlyChecklists.enabled?
  end

  def find_issue
    @issue = Issue.visible.find_by(id: params[:issue_id])
    render_not_found unless @issue && FriendlyChecklists::Policy.can_view?(User.current, @issue)
  end

  def find_item
    @item = FriendlyChecklistItem.find_by(id: params[:id])
    @issue = @item&.issue
    render_not_found unless @issue && FriendlyChecklists::Policy.can_view?(User.current, @issue)
  end

  def checklist_params
    raw = params[:checklist]
    unless raw.is_a?(ActionController::Parameters)
      raise FriendlyChecklists::Invalid.new('checklist must be an object', key: :fcl_error_not_object, name: 'checklist')
    end

    raw.to_unsafe_h.slice('subject', 'is_done', 'is_section', 'position')
  end

  def parse_bool(value, name)
    unless BOOL_VALUES.key?(value)
      raise FriendlyChecklists::Invalid.new("#{name} must be a boolean", key: :fcl_error_not_boolean, name: name)
    end

    BOOL_VALUES[value]
  end

  def parse_position(value)
    return nil if value.nil?

    position = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
    if position.nil?
      raise FriendlyChecklists::Invalid.new('position must be an integer', key: :fcl_error_not_integer, name: 'position')
    end

    position
  end

  # Moves the item to a 1-based position (clamped) via the module reorder API.
  def move(item, position)
    ids = @issue.friendly_checklist_items.reorder(:position, :id).pluck(:id)
    ids.delete(item.id)
    index = (position - 1).clamp(0, ids.size)
    ids.insert(index, item.id)
    FriendlyChecklists.reorder!(@issue, User.current, ids)
  end

  def item_json(item)
    {
      id: item.id,
      issue_id: item.issue_id,
      subject: item.subject,
      is_done: item.is_done,
      is_section: item.is_section,
      position: item.position,
      assigned_to_id: item.assigned_to_id,
      due_date: item.due_date&.iso8601,
      done_by_id: item.done_by_id,
      done_at: item.done_at&.utc&.iso8601,
      created_at: item.created_at&.utc&.iso8601,
      updated_at: item.updated_at&.utc&.iso8601
    }
  end

  def render_not_found(_error = nil)
    head :not_found
  end

  def render_forbidden(_error = nil)
    render json: { errors: [l(:notice_not_authorized)] }, status: :forbidden
  end

  def error_message(error)
    return error.message unless error.respond_to?(:key) && error.key

    error.args.empty? ? l(error.key) : l(error.key, error.args)
  end

  def render_invalid(error, messages = nil)
    render json: { errors: messages.presence || [error_message(error)] }, status: :unprocessable_entity
  end

  def render_limit(error)
    key = error.scope == :request ? :fcl_error_too_many_at_once : :fcl_error_too_many
    message = error.limit ? l(key, count: error.limit) : error.message
    render json: { errors: [message] }, status: :unprocessable_entity
  end
end
