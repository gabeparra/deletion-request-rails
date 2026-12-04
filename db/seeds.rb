{ "sample-0001" => %w[blue green], "sample-0002" => %w[orange] }.each do |subject_ref, labels|
  labels.each { |label| SampleRecord.find_or_create_by!(subject_ref: subject_ref, label: label) }
end
