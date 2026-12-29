#!/usr/bin/env ruby
# frozen_string_literal: true

# Usage:
#   ruby build_cv.rb                       # public CV data -> cv-data.tex
#   ruby build_cv.rb --evidence FILE --output private/cv-data.tex
#                                          # private CV: links every item to its supporting documents
#                                          # (see ../CV_documents/evidence.yml and build_private_cv.sh)

require "yaml"
require "fileutils"
require "date"
require "optparse"

ROOT = File.expand_path("..", __dir__)
DATA_DIR = File.join(ROOT, "_data")

options = { output: File.join(__dir__, "cv-data.tex") }
OptionParser.new do |parser|
  parser.on("--evidence FILE", "YAML file mapping CV items to supporting documents") { |v| options[:evidence] = File.expand_path(v) }
  parser.on("--output FILE", "Generated TeX data file") { |v| options[:output] = File.expand_path(v) }
end.parse!
OUTPUT = options[:output]

def load_data(name)
  YAML.load_file(File.join(DATA_DIR, name), aliases: true)
end

def tex(value)
  value.to_s.gsub("\\", "\\textbackslash{}")
       .gsub(/([#$%&_{}])/) { "\\#{Regexp.last_match(1)}" }
       .gsub("~", "\\textasciitilde{}")
       .gsub("^", "\\textasciicircum{}")
       .gsub(/"([^"]*)"/, "``\\1''")
end

def tex_url(value)
  value.to_s.gsub(/([#$%&_{}])/) { "\\#{Regexp.last_match(1)}" }
end

def link(url, label)
  "\\href{#{tex_url(url)}}{#{tex(label)}}"
end

# Supporting documents for the private CV. Without --evidence every reference is empty,
# so the public CV is unchanged.
class Evidence
  GROUPS = {
    "education" => "Education",
    "research_experience" => "Research Experience",
    "awards" => "Grants and Awards",
    "talks" => "Seminars and Conferences",
    "other_scientific_meetings" => "Seminars and Conferences",
    "teaching_year" => "Teaching",
    "teaching" => "Teaching",
    "outreach_and_volunteering" => "Outreach and Volunteering",
    "research_stays" => "Research Stays",
    "academic_activities" => "Academic Activities Organized",
    "referee_service" => "Referee Service",
    "languages" => "Languages",
    "other" => "Other Documents"
  }.freeze
  GROUP_ORDER = GROUPS.values.uniq.freeze
  IMAGE_EXTENSIONS = %w[.jpg .jpeg .png].freeze

  def self.disabled
    new(nil, nil)
  end

  def initialize(file, link_dir)
    @entries = []
    @docs = []
    return unless file

    base = File.dirname(file)
    @entries = Array(YAML.load_file(file))
    docs = {}
    @entries.each_with_index do |entry, index|
      kind = entry["kind"]
      abort "#{file}: entry #{index + 1} has unknown kind #{kind.inspect}" unless GROUPS.key?(kind)
      entry["anchor"] = "cvref-#{index + 1}"
      entry["uses"] = 0
      entry["docs"] = Array(entry["files"]).map do |relative|
        path = File.expand_path(relative, base)
        abort "#{file}: missing document #{relative}" unless File.file?(path)
        doc = docs[path] ||= { path: path, group: GROUPS.fetch(kind), refs: [], position: docs.size }
        doc[:refs] << entry
        doc
      end
      abort "#{file}: entry #{index + 1} lists no files" if entry["docs"].empty?
      entry["item"] = entry["title"] if kind == "other"
    end

    FileUtils.rm_rf(link_dir)
    FileUtils.mkdir_p(link_dir)
    @docs = docs.values.sort_by { |doc| [GROUP_ORDER.index(doc[:group]), doc[:position]] }
    @docs.each_with_index do |doc, index|
      doc[:id] = index + 1
      extension = File.extname(doc[:path]).downcase
      abort "Unsupported document type: #{doc[:path]}" unless extension == ".pdf" || IMAGE_EXTENSIONS.include?(extension)
      doc[:image] = IMAGE_EXTENSIONS.include?(extension)
      # LaTeX copes badly with spaces and accents in file names: link each file under a plain name.
      doc[:tex_path] = File.join(link_dir, "doc#{doc[:id]}#{extension}")
      FileUtils.ln_s(doc[:path], doc[:tex_path])
    end
  end

  def enabled?
    !@docs.empty?
  end

  # TeX to append to the CV item described by `item`; empty when no document supports it.
  def ref(kind, key = nil, item:, date: nil, year: nil)
    matches = @entries.select do |entry|
      entry["kind"] == kind &&
        (key.nil? || entry["key"].to_s == key.to_s) &&
        (entry["date"].nil? || entry["date"].to_s == date.to_s) &&
        (entry["year"].nil? || entry["year"].to_s == year.to_s)
    end
    matches.map do |entry|
      entry["uses"] += 1
      abort "Evidence entry #{entry["key"].inspect} matches several CV items: add a date or year" if entry["uses"] > 1
      entry["item"] = item
      label = entry.fetch("label", "certificate")
      label += "s" if entry["docs"].size > 1
      numbers = entry["docs"].map { |doc| "\\hyperlink{evdoc-#{doc[:id]}}{D#{doc[:id]}}" }.join(", ")
      "\\CVEvidenceRef{#{entry["anchor"]}}{#{tex(label)} #{numbers}}"
    end.join
  end

  # The item's title followed by its document links or, in the private CV, marked as
  # unjustified when no document supports it.
  def mark(title_tex, suffix)
    return title_tex unless enabled?
    return "#{title_tex}#{suffix}" unless suffix.empty?

    @unjustified = unjustified + 1
    "\\CVUnjustified{#{title_tex}}"
  end

  def unjustified
    @unjustified || 0
  end

  def check_all_used!
    unused = @entries.reject { |entry| entry["kind"] == "other" || entry["uses"].positive? }
    return if unused.empty?

    abort "Evidence entries that match no CV item:\n" + unused.map { |entry| "  - #{entry["kind"]}: #{entry["key"]}" }.join("\n")
  end

  def appendix
    lines = []
    @docs.group_by { |doc| doc[:group] }.each do |group, docs|
      lines << "\\CVEvidenceIndexGroup{#{tex(group)}}{%"
      docs.each { |doc| lines << "\\CVEvidenceIndexItem{#{doc[:id]}}{#{title(doc)}}" }
      lines << "}"
    end
    lines << "\\CVEvidenceDocuments"
    @docs.group_by { |doc| doc[:group] }.each do |group, docs|
      lines << "\\CVEvidenceNextGroup{#{tex(group)}}"
      docs.each do |doc|
        command = doc[:image] ? "\\CVEvidenceImage" : "\\CVEvidencePDF"
        back = doc[:refs].map do |entry|
          entry["kind"] == "other" ? "not listed in the CV" : "\\hyperlink{#{entry["anchor"]}}{#{tex(entry["item"])}}"
        end.uniq.join("; ")
        lines << "#{command}{#{doc[:id]}}{#{doc[:tex_path]}}{#{title(doc)}}{#{back}}"
      end
    end
    lines
  end

  private

  def title(doc)
    entry = doc[:refs].first
    items = doc[:refs].map { |ref| ref["item"] }.uniq
    if items.size > 1
      label = entry.fetch("label", "certificate")
      return tex("#{label[0].upcase}#{label[1..]}: #{items.join("; ")}")
    end
    name = entry["kind"] == "other" ? entry["title"] : entry["item"]
    path = File.basename(doc[:path], ".*").tr("_", " ")
    doc[:refs].size == 1 && entry["docs"].size > 1 ? "#{tex(name)} (#{tex(path)})" : tex(name)
  end
end

EVIDENCE =
  if options[:evidence]
    Evidence.new(options[:evidence], File.join(File.dirname(OUTPUT), "evidence"))
  else
    Evidence.disabled
  end

evidence = EVIDENCE

def entry(title, institution, period, detail, suffix = "")
  "\\CVEntry{#{EVIDENCE.mark(tex(title), suffix)}}{#{tex(institution)}}{#{tex(period)}}{#{tex(detail)}}"
end

cv = load_data("cv.yml")
research = load_data("research.yml")
talks = load_data("talks.yml")
teaching = load_data("teaching.yml")
miscellany = load_data("miscellany.yml")

publications = research.fetch("publications", []).map do |publication|
  citation = tex(publication.fetch("citation"))
  doi = publication["doi"]
  doi ? "\\item #{citation} [#{link(doi, publication.fetch("doi_label", "link"))}]" : "\\item #{citation}"
end

preprints = research.fetch("preprints", []).map do |preprint|
  citation = tex(preprint.fetch("citation"))
  doi = preprint["doi"]
  doi ? "\\item #{citation} [#{link(doi, preprint.fetch("doi_label", "link"))}]" : "\\item #{citation}"
end

scientific_contributions = talks.flat_map do |year_group|
  year_group.fetch("talks", []).select { |talk| talk["category"] == "scientific_contribution" }
end

talk_entry = lambda do |talk|
  event = talk.fetch("event")
  suffix = evidence.ref("talks", event, date: talk["date"], item: "#{event} (#{talk["date"]})")
  event = link(talk["event_url"], event) if talk["event_url"]
  "\\CVTalk{#{evidence.mark(tex(talk.fetch("title")), suffix)}}{#{event}}{#{tex(talk.fetch("date"))}}{#{tex(talk["note"])}}"
end

contributions_by_type = scientific_contributions.group_by { |talk| talk.fetch("contribution_type") }

teaching_groups = teaching.map do |year_group|
  courses = year_group.fetch("courses", []).map do |course|
    name = course.fetch("name")
    suffix = evidence.ref("teaching", name, year: year_group["year"], item: "#{name}, #{course["degree"]} (#{year_group["year"]})")
    translation = course["translation"]
    name = "#{name} (#{translation})" if translation
    degree = course.fetch("degree")
    degree = link(course["degree_url"], degree) if course["degree_url"]
    "\\CVCourse{#{evidence.mark(tex(name), suffix)}}{#{degree}}"
  end

  year = year_group["year"]
  year_suffix = year ? evidence.ref("teaching_year", year, item: "Teaching #{year}") : ""
  { year: year, year_suffix: year_suffix, courses: courses }
end

lines = []
lines << "% Generated by build_cv.rb. Do not edit directly."
lines << "\\newcommand{\\CVName}{#{tex(cv.dig("personal", "name"))}}"
lines << "\\newcommand{\\CVTitle}{#{tex(cv.dig("personal", "title"))}}"
lines << "\\newcommand{\\CVLastUpdated}{#{Date.today.strftime("%d %B %Y")}}"
lines << "\\newcommand{\\CVPersonalDetails}{%"
lines << "  \\textbf{Location:} #{tex(cv.dig("personal", "location"))}\\\\[2pt]"
lines << "  \\textbf{Nationality:} #{tex(cv.dig("personal", "nationality"))}\\\\[2pt]"
lines << "  \\textbf{Date of birth:} #{tex(cv.dig("personal", "date_of_birth"))}\\\\[2pt]"
lines << "  \\textbf{Email:} \\texttt{#{tex(cv.dig("personal", "email"))}}\\\\[2pt]"
lines << "  \\textbf{Personal webpage:} #{link(cv.dig("personal", "website"), cv.dig("personal", "website"))}\\\\[2pt]"
lines << "  \\textbf{ORCID:} #{link(cv.dig("personal", "orcid"), cv.dig("personal", "orcid"))}"
lines << "}"
lines << "\\newcommand{\\CVBio}{#{tex(cv.fetch("bio"))}}"
lines << "\\newcommand{\\CVEducation}{%"
cv.fetch("education").each do |item|
  suffix = evidence.ref("education", item["degree"], item: item["degree"])
  lines << entry(item["degree"], item["institution"], item["period"], item["detail"], suffix)
end
lines << "}"
lines << "\\newcommand{\\CVResearchExperience}{%"
cv.fetch("research_experience").each do |item|
  suffix = evidence.ref("research_experience", item["role"], item: "#{item["role"]} (#{item["period"]})")
  lines << entry(item["role"], item["institution"], item["period"], item["detail"], suffix)
end
lines << "}"
research_stays = Array(cv["research_stays"])
lines << "\\newif\\ifCVHasResearchStays"
lines << (research_stays.empty? ? "\\CVHasResearchStaysfalse" : "\\CVHasResearchStaystrue")
lines << "\\newcommand{\\CVResearchStays}{%"
research_stays.each do |item|
  suffix = evidence.ref("research_stays", item["role"], item: "#{item["role"]} (#{item["period"]})")
  lines << entry(item["role"], item["institution"], item["period"], item["detail"], suffix)
end
lines << "}"
other_scientific_meetings = Array(cv["other_scientific_meetings_attended"])
lines << "\\newif\\ifCVHasOtherScientificMeetings"
lines << (other_scientific_meetings.empty? ? "\\CVHasOtherScientificMeetingsfalse" : "\\CVHasOtherScientificMeetingstrue")
lines << "\\newcommand{\\CVOtherScientificMeetings}{%"
other_scientific_meetings.each do |item|
  suffix = evidence.ref("other_scientific_meetings", item.fetch("event"), item: "#{item["event"]} (#{item["period"]})")
  lines << "\\CVMeeting{#{evidence.mark(tex(item.fetch("event")), suffix)}}{#{tex(item["institution"])} }{#{tex(item.fetch("period"))}}{#{tex(item["detail"])}}"
end
lines << "}"
lines << "\\newcommand{\\CVAwards}{%"
cv.fetch("awards").each do |item|
  suffix = evidence.ref("awards", item["name"], item: "#{item["name"]} (#{item["year"]})")
  lines << entry(item["name"], item["organization"], item["year"], item["detail"], suffix)
end
lines << "}"
lines << "\\newcommand{\\CVPublications}{\\begin{enumerate}[leftmargin=*,label={[\\arabic*]},itemsep=2pt,topsep=0pt]#{publications.join}\\end{enumerate}}"
lines << "\\newcommand{\\CVPreprints}{\\begin{enumerate}[leftmargin=*,label={[\\arabic*]},itemsep=2pt,topsep=0pt]#{preprints.join}\\end{enumerate}}"
lines << "\\newcommand{\\CVInvitedConferenceTalks}{%"
lines.concat(contributions_by_type.fetch("invited_conference_talk", []).map { |talk| talk_entry.call(talk) })
lines << "}"
lines << "\\newcommand{\\CVContributedConferenceTalks}{%"
lines.concat(contributions_by_type.fetch("contributed_conference_talk", []).map { |talk| talk_entry.call(talk) })
lines << "}"
lines << "\\newcommand{\\CVSeminars}{%"
lines.concat(contributions_by_type.fetch("seminar", []).map { |talk| talk_entry.call(talk) })
lines << "}"
lines << "\\newcommand{\\CVPosters}{%"
lines.concat(contributions_by_type.fetch("poster", []).map { |talk| talk_entry.call(talk) })
lines << "}"
lines << "\\newcommand{\\CVTeaching}{%"
teaching_groups.each do |group|
  if group[:year]
    lines << "\\CVTeachingYear{#{tex(group[:year])}#{group[:year_suffix]}}{%"
    lines.concat(group[:courses])
    lines << "}"
  else
    lines.concat(group[:courses])
  end
end
lines << "}"
outreach_and_volunteering = Array(cv["outreach_and_volunteering"])
lines << "\\newif\\ifCVHasOutreachAndVolunteering"
lines << (outreach_and_volunteering.empty? ? "\\CVHasOutreachAndVolunteeringfalse" : "\\CVHasOutreachAndVolunteeringtrue")
lines << "\\newcommand{\\CVOutreachAndVolunteering}{%"
outreach_and_volunteering.each do |item|
  suffix = evidence.ref("outreach_and_volunteering", item["activity"], item: "#{item["activity"]} (#{item["period"]})")
  lines << "\\CVCompactEntry{#{evidence.mark(tex(item["activity"]), suffix)}}{}{#{tex(item["period"])}}{#{tex(item["detail"])}}"
end
lines << "}"
academic_activities = Array(cv["academic_activities_organized"])
lines << "\\newif\\ifCVHasAcademicActivitiesOrganized"
lines << (academic_activities.empty? ? "\\CVHasAcademicActivitiesOrganizedfalse" : "\\CVHasAcademicActivitiesOrganizedtrue")
lines << "\\newcommand{\\CVAcademicActivitiesOrganized}{%"
academic_activities.each do |item|
  detail = item["detail_tex"] || tex(item["detail"])
  suffix = evidence.ref("academic_activities", item["activity"], item: "#{item["activity"]} (#{item["period"]})")
  lines << "\\CVCompactEntry{#{evidence.mark(tex(item["activity"]), suffix)}}{}{#{tex(item["period"])}}{#{detail}}"
end
lines << "}"
referee_service = Array(cv["referee_service"])
lines << "\\newif\\ifCVHasRefereeService"
lines << (referee_service.empty? ? "\\CVHasRefereeServicefalse" : "\\CVHasRefereeServicetrue")
lines << "\\newcommand{\\CVRefereeService}{%"
referee_service.each do |item|
  suffix = evidence.ref("referee_service", item["journal"], item: "Referee for #{item["journal"]}")
  lines << "\\CVReferee{#{evidence.mark(tex(item["journal"]), suffix)}}{#{tex(item["period"])}}"
end
lines << "}"
languages_suffix = evidence.ref("languages", item: "Languages")
lines << "\\newcommand{\\CVLanguages}{#{evidence.mark(cv.fetch("languages").map { |item| tex(item) }.join("; "), languages_suffix)}}"

lines << "\\newif\\ifCVHasEvidence"
if evidence.enabled?
  evidence.check_all_used!
  lines << "\\CVHasEvidencetrue"
  lines << "\\newcommand{\\CVUnjustifiedCount}{#{evidence.unjustified}}"
  lines << "\\newcommand{\\CVEvidenceAppendix}{%"
  lines.concat(evidence.appendix)
  lines << "}"
else
  lines << "\\CVHasEvidencefalse"
end

FileUtils.mkdir_p(File.dirname(OUTPUT))
File.write(OUTPUT, lines.join("\n") + "\n")
puts "Generated #{OUTPUT}"
