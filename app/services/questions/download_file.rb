module Questions
  # A generated download: the bytes (io), the file name to offer and its content type.
  DownloadFile = Struct.new(:io, :filename, :content_type, keyword_init: true)
end
