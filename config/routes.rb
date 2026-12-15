# frozen_string_literal: true

Rails.application.routes.draw do
  scope 'issues/:issue_id', constraints: { issue_id: /\d+/ } do
    post   'checklist_items',            to: 'friendly_checklist_items#create',  as: 'issue_friendly_checklist_items'
    post   'checklist_items/reorder',    to: 'friendly_checklist_items#reorder', as: 'reorder_issue_friendly_checklist_items'
    patch  'checklist_items/:id',        to: 'friendly_checklist_items#update',  as: 'issue_friendly_checklist_item', constraints: { id: /\d+/ }
    delete 'checklist_items/:id',        to: 'friendly_checklist_items#destroy', constraints: { id: /\d+/ }
    post   'checklist_items/:id/toggle', to: 'friendly_checklist_items#toggle',  as: 'toggle_issue_friendly_checklist_item', constraints: { id: /\d+/ }
  end

  # JSON REST API on the legacy checklist paths. While the legacy redmine_checklists
  # plugin is installed its identical routes load first and win; that is intended.
  scope format: true, constraints: { format: 'json' } do
    get    'issues/:issue_id/checklists', to: 'friendly_checklists_api#index',   constraints: { issue_id: /\d+/ }
    post   'issues/:issue_id/checklists', to: 'friendly_checklists_api#create',  constraints: { issue_id: /\d+/ }
    put    'checklists/:id',              to: 'friendly_checklists_api#update',  constraints: { id: /\d+/ }
    patch  'checklists/:id',              to: 'friendly_checklists_api#update',  constraints: { id: /\d+/ }
    delete 'checklists/:id',              to: 'friendly_checklists_api#destroy', constraints: { id: /\d+/ }
  end
end
