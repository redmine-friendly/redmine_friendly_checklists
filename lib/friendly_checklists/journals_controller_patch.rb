# frozen_string_literal: true

module FriendlyChecklists
  module JournalsControllerPatch
    def self.prepended(base)
      base.before_action :fcl_block_checklist_diff, only: :diff
    end

    private

    def fcl_block_checklist_diff
      return if params[:detail_id].blank?

      detail = @journal.details.find_by(id: params[:detail_id])
      return unless detail && FriendlyChecklists::DetailRenderer.checklist_detail?(detail)

      render_404
    end
  end
end
