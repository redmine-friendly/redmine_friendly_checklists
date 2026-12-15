# frozen_string_literal: true

class FriendlyChecklistItemsController < ApplicationController
  before_action :require_enabled
  before_action :find_issue

  rescue_from ActiveRecord::RecordNotFound, with: :render_item_gone
  rescue_from FriendlyChecklists::NotAuthorized, with: :render_forbidden
  rescue_from FriendlyChecklists::Invalid, with: :render_invalid
  rescue_from FriendlyChecklists::LimitExceeded, with: :render_limit
  rescue_from ActionController::ParameterMissing do
    render_failure([l(:fcl_error_bad_request)], :unprocessable_entity)
  end
  rescue_from ActiveRecord::RecordInvalid do |e|
    render_invalid(e, e.record.errors.full_messages)
  end

  def create
    raise FriendlyChecklists::Invalid.new('text must be a string', key: :fcl_error_not_string, name: 'text') unless params[:text].is_a?(String)

    items = FriendlyChecklists::TextParser.parse(params[:text])
    FriendlyChecklists.add_items!(issue: @issue, user: User.current, items: items)
    render_block
  end

  def update
    unless params[:item].is_a?(ActionController::Parameters)
      raise FriendlyChecklists::Invalid.new('item must be an object', key: :fcl_error_not_object, name: 'item')
    end

    attrs = params[:item].permit(:subject, :assigned_to_id, :due_date).to_h
    FriendlyChecklists.update_item!(find_item, User.current, attrs)
    render_block
  end

  def toggle
    done = params[:done].to_s
    raise FriendlyChecklists::Invalid.new('done must be 0 or 1', key: :fcl_error_bad_request) unless %w[0 1].include?(done)

    FriendlyChecklists.toggle!(find_item, User.current, done: done == '1')
    render_block
  end

  def destroy
    FriendlyChecklists.destroy_item!(find_item, User.current)
    render_block
  end

  def reorder
    ids = params[:ids]
    unless ids.is_a?(Array) && ids.all? { |v| v.to_s =~ /\A\d+\z/ }
      raise FriendlyChecklists::Invalid.new('ids must be an array of item ids', key: :fcl_error_invalid_order)
    end

    FriendlyChecklists.reorder!(@issue, User.current, ids)
    render_block
  end

  private

  def require_enabled
    head :not_found unless FriendlyChecklists.enabled?
  end

  def find_issue
    @issue = Issue.visible.find_by(id: params[:issue_id])
    return head :not_found unless @issue && FriendlyChecklists::Policy.can_view?(User.current, @issue)

    @done_ratio_before = @issue.done_ratio
  end

  def find_item
    @issue.friendly_checklist_items.find(params[:id])
  end

  def fresh_issue
    @fresh_issue ||= Issue.find_by(id: @issue.id)
  end

  def block_html
    return nil unless fresh_issue

    render_to_string(partial: 'friendly_checklist_items/block', formats: [:html], locals: { issue: fresh_issue })
  end

  def render_block
    html = block_html
    return head(:not_found) unless html

    data = { ok: true, html: html, lock_version: fresh_issue.lock_version }
    ratio = fresh_issue.done_ratio
    if ratio != @done_ratio_before
      data[:done_ratio] = ratio
      data[:progress] = view_context.progress_bar(ratio.to_i, legend: "#{ratio.to_i}%")
    end
    render json: data
  end

  def render_failure(errors, status)
    html = block_html
    return head(:not_found) unless html

    render json: { ok: false, errors: errors, html: html }, status: status
  end

  def render_limit(error)
    key = error.scope == :request ? :fcl_error_too_many_at_once : :fcl_error_too_many
    message = error.limit ? l(key, count: error.limit) : error.message
    render_failure([message], :unprocessable_entity)
  end

  def render_item_gone(_error = nil)
    return head(:not_found) unless @issue

    render_failure([l(:fcl_error_item_gone)], :not_found)
  end

  def render_forbidden(_error = nil)
    render_failure([l(:notice_not_authorized)], :forbidden)
  end

  def error_message(error)
    return error.message unless error.respond_to?(:key) && error.key

    error.args.empty? ? l(error.key) : l(error.key, error.args)
  end

  def render_invalid(error, messages = nil)
    render_failure(messages.presence || [error_message(error)], :unprocessable_entity)
  end
end
