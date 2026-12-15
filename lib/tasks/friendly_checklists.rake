# frozen_string_literal: true

namespace :redmine do
  namespace :friendly_checklists do
    desc 'Import legacy checklists (redmine_checklists). Audit only by default; APPLY=1 writes; FORCE=1 allows re-import on an enabled plugin.'
    task import_legacy: :environment do
      apply = ENV['APPLY'] == '1'
      importer = FriendlyChecklists::Importer.new
      print_result = lambda do |result|
        next unless result

        result.stats.each { |k, v| puts "#{k}: #{v}" }
        result.warnings.each { |w| puts "WARNING: #{w}" }
        result.blocking.each { |b| puts "BLOCKING: #{b}" }
      end
      begin
        result = apply ? importer.apply!(force: ENV['FORCE'] == '1') : importer.audit
      rescue FriendlyChecklists::Importer::VerificationFailed => e
        puts 'VERIFICATION FAILED - transaction rolled back, nothing written'
        print_result.call(e.result)
        puts e.message
        exit 1
      rescue FriendlyChecklists::Importer::Blocked => e
        puts 'AUDIT BLOCKED - nothing written'
        print_result.call(e.result)
        puts e.message
        exit 1
      end
      puts "MODE: #{apply ? 'APPLY' : 'AUDIT (nothing written)'}"
      print_result.call(result)
      if result.blocking.any?
        puts 'AUDIT BLOCKED - nothing written'
        exit 1
      end
    end

    desc 'Grant friendly permissions and remove legacy done/edit checklist permissions; prints JSON manifest'
    task freeze_legacy: :environment do
      if FriendlyChecklists::LegacyPermissions.frozen_already?
        puts 'nothing to freeze - already frozen? use the first manifest'
        exit 1
      end
      puts FriendlyChecklists::LegacyPermissions.freeze!.to_json
    end

    desc "Restore legacy permissions: MANIFEST='<json from freeze_legacy>'"
    task unfreeze_legacy: :environment do
      if ENV['MANIFEST'].to_s.strip.empty?
        puts "usage: rake redmine:friendly_checklists:unfreeze_legacy MANIFEST='<json from freeze_legacy>'"
        exit 1
      end
      begin
        manifest = JSON.parse(ENV['MANIFEST'])
      rescue JSON::ParserError
        puts 'MANIFEST is not valid JSON'
        exit 1
      end
      FriendlyChecklists::LegacyPermissions.unfreeze!(manifest)
      puts 'restored'
    end
  end
end
